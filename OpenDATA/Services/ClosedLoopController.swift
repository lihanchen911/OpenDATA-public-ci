import Foundation
import AudioToolbox
import OpenDATACore

enum ClosedLoopPhase: String, Equatable {
    case idle
    case candidateReady
    case uploading
    case readyToBrew
    case countdown
    case taring
    case extracting
    case awaitingFeedback
    case completed
    case paused

    var title: String {
        switch self {
        case .idle: return "未开始"
        case .candidateReady: return "候选曲线已生成"
        case .uploading: return "正在下发并回读"
        case .readyToBrew: return "等待换粉与启动确认"
        case .countdown: return "监督式备粉倒计时"
        case .taring: return "电子秤去皮与门禁复核"
        case .extracting: return "萃取监控与自动停萃中"
        case .awaitingFeedback: return "等待本杯口味反馈"
        case .completed: return "本轮闭环已结束"
        case .paused: return "已暂停（门禁未过或用户暂停）"
        }
    }
}

@MainActor
final class ClosedLoopController: ObservableObject {
    weak var app: AppModel?

    @Published var autonomy: AutonomyLevel = .l2SemiAuto
    @Published var bean = BeanProfileInput()
    @Published var batchSize = 3
    @Published var interShotCountdown = 120
    @Published var hardMaxShotSeconds: Double = 55
    @Published var preferAI = true

    @Published var phase: ClosedLoopPhase = .idle
    @Published var statusMessage = "闭环尚未开始。先填写豆子信息并选择自主等级。"
    @Published var candidate: BrewProfile?
    @Published var lastAdjustment: TuningAdjustment?
    @Published var feedbackTags: Set<String> = []
    @Published var feedbackNote = ""
    @Published var currentIteration = 1
    @Published var completedInBatch = 0
    @Published var remainingCountdown: Double = 0
    @Published var checks: [SafetyCheck] = []
    @Published var lastCompletedShotID: UUID?
    @Published var lastUploadNote = "尚未下发"
    @Published var uploadUsedVolumeCeiling = false
    @Published var liveYieldG = 0.0
    @Published var liveSamples: [BrewSample] = []
    @Published var scaleBaselineMethod = ""
    @Published var isBusy = false

    private var runToken = UUID()
    private var tickTask: Task<Void, Never>?
    private var uploadedCandidate: BrewProfile?
    private var shotSamples: [BrewSample] = []
    private var shotStartDate = Date()
    private var scaleBaselineG = 0.0
    private var targetFinishG = 36.0
    private var profileAtShot: BrewProfile?
    private var sawBrewActivity = false
    private var idleTicks = 0
    private var stopRequested = false
    private var abortBatchOnFinish = false
    private var highPressureStrikes = 0
    private var shotInitialVolume = 0.0
    private var lastDisconnectBeepAt = Date.distantPast
    private var stopInFlight = false

    init() {
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                self?.tick()
            }
        }
    }

    var scaleSourceDescription: String {
        guard let app else { return "无" }
        if app.scale.isConnected { return "直连秤：\(app.scale.connectedName)" }
        if app.machine.connectedScaleName != nil { return "机身秤：\(app.machine.connectedScaleName ?? "")" }
        return "未检测到电子秤"
    }

    private func currentScaleReading() -> (hasFresh: Bool, age: Double, weight: Double, canTare: Bool) {
        guard let app else { return (false, 999, 0, false) }
        if app.scale.isConnected {
            return (app.scale.sampleAgeSeconds <= 1.5, app.scale.sampleAgeSeconds, app.scale.weightG, true)
        }
        let m = app.machine
        let hasScaleSignal = m.connectedScaleName != nil || abs(m.telemetry.weight1415G) > 0.01 || abs(m.telemetry.weight1412G) > 0.01 || m.isMockMode
        if m.isConnected && hasScaleSignal {
            return (m.telemetryAgeSeconds <= 1.5, m.telemetryAgeSeconds, m.telemetry.weightG, false)
        }
        return (false, 999, 0, false)
    }

    func refreshChecks() {
        guard let app, let c = candidate else { return }
        let m = app.machine
        let scale = currentScaleReading()
        let snap = SafetySnapshot(
            isConnected: m.isConnected, isReady: m.isReady, status: m.runStatus,
            errorCode: m.telemetry.errorCode, brewTempC: m.telemetry.brewTempC,
            targetBrewTempC: c.brewTempC, brewBoilerEnabled: m.config.brewBoilerEnabled,
            pressureBar: m.telemetry.pressureBar, telemetryAgeS: m.telemetryAgeSeconds,
            hasFreshScale: scale.hasFresh, scaleAgeS: scale.age, scaleWeightG: scale.weight,
            profileUploaded: uploadedCandidate == c && m.lastUploadedProfileID == c.id,
            readbackVerified: uploadedCandidate == c && m.lastUploadVerified
        )
        let updated = SafetyGate.evaluate(snapshot: snap, profile: c, autonomy: autonomy,
                                          requireReadback: app.settings.strictReadback,
                                          maxPressureCap: app.settings.maxAutoPressure,
                                          brewTempToleranceC: app.settings.brewTempTolerance)
        if updated != checks { checks = updated }
    }

    // MARK: - 启动与下发

    func startClosedLoop() async {
        guard !isBusy else { return }
        runToken = UUID()
        let token = runToken
        feedbackTags.removeAll()
        feedbackNote = ""
        lastCompletedShotID = nil
        completedInBatch = 0
        currentIteration = 1
        uploadedCandidate = nil
        candidate = nil
        stopRequested = false
        abortBatchOnFinish = false
        runToken = token

        if autonomy != .l1Suggest {
            guard let app, app.machine.isConnected, app.machine.isReady else {
                statusMessage = "L2/L3 闭环需要咖啡机已连接并完成初始化；也可先用 L1 方案建议离线生成。"
                phase = .paused
                return
            }
        }
        isBusy = true
        defer { isBusy = false }
        statusMessage = preferAI && app?.ai.hasAPIKey == true ? "DeepSeek 正在按豆子信息设计首杯基线…" : "本地萃取模型正在生成首杯基线…"

        let initial = await makeInitialAdjustment()
        guard token == runToken else { return }
        candidate = initial.profile
        lastAdjustment = initial
        targetFinishG = initial.profile.finishKind == .weight ? initial.profile.finishValue : bean.targetYieldG

        if autonomy == .l1Suggest {
            phase = .candidateReady
            statusMessage = "L1 模式：首杯曲线已生成。你可以确认后手动保存、下发或到曲线页启动。"
        } else {
            await uploadCandidate()
        }
    }

    private func makeInitialAdjustment() async -> TuningAdjustment {
        guard let app else { return ClosedLoopTuner.initial(input: bean) }
        if preferAI && app.ai.hasAPIKey {
            do {
                let adj = try await app.ai.proposeClosedLoopAI(input: bean, current: nil, lastShot: nil,
                                                               feedback: TasteFeedback(), iteration: 0)
                return adj
            } catch {
                app.machine.log("首杯 AI 生成失败，回退本地算法：\(error.localizedDescription)")
            }
        }
        return ClosedLoopTuner.initial(input: bean)
    }

    private func finishOverrideForCurrentScale(_ profile: BrewProfile) -> (kind: FinishKind, value: Double)? {
        guard let app else { return nil }
        // 机身未连接自己的电子秤时，机身重量目标不可用；改用泵水量安全上限 + iPhone 监控秤停萃。
        if profile.finishKind == .weight && app.machine.connectedScaleName == nil {
            return (.volume, app.settings.volumeCeilingMl)
        }
        return nil
    }

    func uploadCandidate() async {
        guard let app, let profile = candidate, !isBusy else { return }
        guard app.machine.isConnected, app.machine.isReady else {
            phase = .paused
            statusMessage = "咖啡机未连接或未就绪，无法下发曲线。请先在设备页连接。"
            return
        }
        isBusy = true
        defer { isBusy = false }
        let token = runToken
        let previousPhase = phase
        phase = .uploading
        lastUploadNote = "正在写入并回读…"

        do {
            if app.machine.config.brewTempTarget != profile.brewTempC {
                try await app.machine.setBrewTemperature(profile.brewTempC)
            }
            let override = finishOverrideForCurrentScale(profile)
            _ = try await app.machine.uploadProfile(profile, isBinding: false, finishOverride: override)
            guard token == runToken else { return }
            uploadedCandidate = profile
            uploadUsedVolumeCeiling = (override != nil)
            lastUploadNote = app.machine.lastUploadSummary
            refreshChecks()
            phase = .readyToBrew
            if app.settings.strictReadback && !app.machine.lastUploadVerified {
                statusMessage = "写入完成但未通过严格回读校验，请检查连接或关闭严格回读（真机确认后）。"
            } else if override != nil {
                statusMessage = "曲线已下发。因使用非机身绑定秤，机器端已设 \(Int(app.settings.volumeCeilingMl))mL 流量安全上限，App 将按秤重自动停萃。请换粉布粉后启动。"
            } else {
                statusMessage = "曲线已下发并回读。请完成换粉、布粉、压粉并放好杯子，然后点击启动。"
            }
        } catch {
            guard token == runToken else { return }
            phase = previousPhase == .countdown ? .paused : .paused
            statusMessage = "下发/回读未完成：\(error.localizedDescription)"
            refreshChecks()
        }
    }

    // MARK: - 启动、去皮与本地安全监控

    func startBrewFromReady() async {
        await startBrewFlow(fromCountdown: false)
    }

    private func startBrewFlow(fromCountdown: Bool) async {
        guard let app, let profile = candidate, !isBusy else { return }
        guard phase == .readyToBrew || phase == .countdown || phase == .paused else { return }
        let token = runToken
        isBusy = true

        if uploadedCandidate != profile || app.machine.lastUploadedProfileID != profile.id {
            isBusy = false
            await uploadCandidate()
            guard token == runToken, uploadedCandidate == profile, phase == .readyToBrew || phase == .paused else { return }
            isBusy = true
        }

        _ = try? await app.machine.refreshStatusNow()
        refreshChecks()
        if !SafetyGate.canStart(checks) {
            let failed = checks.filter { $0.blocking && !$0.passed }.map { $0.title }.joined(separator: "、")
            phase = autonomy == .l3SupervisedBatch ? .paused : .readyToBrew
            statusMessage = "安全门禁未通过，未启动萃取：\(failed)"
            isBusy = false
            return
        }

        phase = .taring
        let tareResult = await acquireScaleBaseline()
        guard token == runToken else { isBusy = false; return }
        guard tareResult.ok else {
            phase = autonomy == .l3SupervisedBatch ? .paused : .readyToBrew
            statusMessage = "去皮/基准确认失败，未启动萃取：\(tareResult.message)"
            isBusy = false
            return
        }

        scaleBaselineG = tareResult.baseline
        scaleBaselineMethod = tareResult.method
        _ = try? await app.machine.refreshStatusNow()
        refreshChecks()
        guard SafetyGate.canStart(checks) else {
            let failed = checks.filter { $0.blocking && !$0.passed }.map { $0.title }.joined(separator: "、")
            phase = autonomy == .l3SupervisedBatch ? .paused : .readyToBrew
            statusMessage = "去皮后复核门禁未通过，未启动萃取：\(failed)"
            isBusy = false
            return
        }

        shotSamples.removeAll()
        liveSamples = []
        shotStartDate = Date()
        targetFinishG = profile.finishKind == .weight ? profile.finishValue : bean.targetYieldG
        profileAtShot = profile
        shotInitialVolume = app.machine.telemetry.volumeMl
        sawBrewActivity = false
        idleTicks = 0
        stopRequested = false
        stopInFlight = false
        abortBatchOnFinish = false
        highPressureStrikes = 0
        liveYieldG = 0
        lastDisconnectBeepAt = .distantPast

        phase = .extracting
        statusMessage = "正在触发曲线萃取…"
        isBusy = false

        do {
            let observed = try await app.machine.triggerUploadedProfileStart()
            guard token == runToken, phase == .extracting else { return }
            if observed {
                statusMessage = "萃取监控中：目标液重 \(String(format: "%.1f", targetFinishG))g，最长 \(Int(hardMaxShotSeconds))s"
            } else {
                statusMessage = "启动脉冲已发但未读到 Profile 状态位；监控仍在运行，请留意机器动作与压力表"
            }
        } catch {
            guard token == runToken, phase == .extracting else { return }
            statusMessage = "启动通讯异常：\(error.localizedDescription)。若泵已运转，请立即按机身按键停机！"
            abortBatchOnFinish = true
        }
    }

    private func acquireScaleBaseline() async -> (ok: Bool, baseline: Double, method: String, message: String) {
        guard let app else { return (false, 0, "", "App 不可用") }
        if app.scale.isConnected {
            statusMessage = "正在通过直连秤执行硬件去皮并验证零位…"
            let ok = await app.scale.tare()
            if ok { return (true, app.scale.weightG, "直连秤硬件去皮归零", "") }
            // 若硬件去皮后读数接近零且稳定，允许受控基准继续
            let w1 = app.scale.weightG
            try? await Task.sleep(nanoseconds: 350_000_000)
            let w2 = app.scale.weightG
            if abs(w1) <= 3.0 && abs(w2) <= 3.0 && abs(w1 - w2) < 0.4 {
                return (true, w2, "去皮回执超时，已确认秤面稳定近零", "")
            }
            return (false, 0, "", "电子秤去皮后仍读数 \(String(format: "%.1f", app.scale.weightG))g，请检查秤面是否清空、秤是否休眠")
        }

        // 机身转发秤没有已公开的去皮指令：要求当前读数稳定后记录相对基准。
        var readings: [Double] = []
        for _ in 0..<4 {
            let r = currentScaleReading()
            guard r.age < 1.5 else { return (false, 0, "", "机身秤读数已超过 1.5s 未更新") }
            readings.append(r.weight)
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        guard let lo = readings.min(), let hi = readings.max(), hi - lo <= 1.2 else {
            return (false, 0, "", "机身秤基准波动过大（\(String(format: "%.1f–%.1f", readings.min() ?? 0, readings.max() ?? 0))g），请在称豆后静置杯子再试")
        }
        return (true, readings.reduce(0, +) / Double(readings.count), "机身秤稳定基准（非硬件去皮）", "")
    }

    func stopBrewEmergency() async {
        guard let app else { return }
        abortBatchOnFinish = true
        guard phase == .extracting || app.machine.isBrewingLikeState else {
            phase = .idle
            statusMessage = "闭环已停止"
            return
        }
        guard !stopInFlight else { return }
        stopInFlight = true
        statusMessage = "正在执行保护性停萃…"
        do {
            try await app.machine.stopBrewing()
            statusMessage = "已请求停萃，正在确认机器回到待机并保存记录…"
        } catch {
            statusMessage = "停萃指令发送失败：\(error.localizedDescription)。请立即按咖啡机机身的停止按键！"
            AudioServicesPlaySystemSound(1005)
        }
        stopInFlight = false
    }

    func pauseCountdown() {
        guard phase == .countdown else { return }
        runToken = UUID() // 使挂起的倒计时任务失效
        phase = .paused
        statusMessage = "倒计时已暂停。换粉布粉压粉完成后，可手动点「立即启动」。"
    }

    func resumeFromPause() async {
        guard phase == .paused || phase == .completed else { return }
        refreshChecks()
        phase = .readyToBrew
        statusMessage = "请确认候选曲线与门禁状态，准备好后启动。"
    }

    func endClosedLoop() async {
        runToken = UUID()
        if phase == .extracting || app?.machine.isBrewingLikeState == true {
            abortBatchOnFinish = true
            try? await app?.machine.stopBrewing()
        } else {
            phase = .idle
            statusMessage = "闭环已结束"
        }
        candidate = nil
        uploadedCandidate = nil
    }

    // MARK: - 反馈与下一杯

    func submitFeedbackAndGenerateNext() async {
        guard let app, !isBusy else { return }
        guard let shotID = lastCompletedShotID, let lastShot = app.shots.first(where: { $0.id == shotID }) else {
            statusMessage = "找不到上一把记录，无法做闭环反馈"
            return
        }
        let feedback = TasteFeedback(tags: feedbackTags, note: feedbackNote)
        app.updateShotFeedback(id: shotID, tags: Array(feedback.tags), note: feedback.note)
        isBusy = true
        let token = runToken
        let baseProfile = candidate ?? lastShot.profileSnapshot

        var adjustment: TuningAdjustment
        var usedFallbackNote = ""
        if preferAI && app.ai.hasAPIKey {
            statusMessage = "DeepSeek 正在结合口味标签和采样曲线设计下一杯…"
            do {
                adjustment = try await app.ai.proposeClosedLoopAI(input: bean, current: baseProfile,
                                                                   lastShot: lastShot, feedback: feedback,
                                                                   iteration: currentIteration)
            } catch {
                adjustment = ClosedLoopTuner.next(current: baseProfile, lastShot: lastShot, input: bean,
                                                  feedback: feedback, historyCount: currentIteration,
                                                  maxPressureCap: app.settings.maxAutoPressure)
                adjustment.usedDeterministicFallback = true
                usedFallbackNote = "（AI 未成功，已自动用本地闭环算法完成调整）"
            }
        } else {
            adjustment = ClosedLoopTuner.next(current: baseProfile, lastShot: lastShot, input: bean,
                                              feedback: feedback, historyCount: currentIteration,
                                              maxPressureCap: app.settings.maxAutoPressure)
        }

        guard token == runToken else { isBusy = false; return }
        isBusy = false
        currentIteration += 1
        candidate = adjustment.profile
        lastAdjustment = adjustment
        feedbackTags.removeAll()
        feedbackNote = ""
        phase = .candidateReady
        statusMessage = "第 \(currentIteration) 杯方案：\(adjustment.changeSummary) \(usedFallbackNote)"

        if autonomy != .l1Suggest {
            await uploadCandidate()
            if token == runToken && phase == .readyToBrew && autonomy == .l3SupervisedBatch {
                if !batchSizeExceededBeforeNext() {
                    remainingCountdown = Double(max(30, interShotCountdown))
                    phase = .countdown
                    statusMessage = "监督式倒计时已开始：请立即换粉、布粉、压粉、放杯并确认秤读数稳定。未完成请点【暂停倒计时】。"
                } else {
                    phase = .completed
                    statusMessage = "本批次 \(batchSize) 杯计划已全部完成，曲线与记录已自动保存。"
                }
            }
        }
    }

    private func batchSizeExceededBeforeNext() -> Bool {
        completedInBatch >= max(1, batchSize)
    }

    func acceptProposalToLibrary() {
        guard let app, let p = candidate else { return }
        var copy = p
        copy.updatedAt = Date()
        app.saveUserProfile(copy, select: false)
        statusMessage += "（已另存到曲线库）"
    }

    // MARK: - 周期采样与本地确定性保护回路（LLM 绝不在此回路中）

    private func tick() {
        guard let app else { return }
        if candidate != nil { refreshChecks() }

        if phase == .countdown {
            remainingCountdown = max(0, remainingCountdown - 0.25)
            if remainingCountdown <= 0 && !isBusy {
                Task { [weak self] in await self?.startBrewFlow(fromCountdown: true) }
            }
            return
        }

        guard phase == .extracting else { return }
        let m = app.machine
        let t = m.telemetry
        let scale = currentScaleReading()

        if !m.isConnected && !m.isMockMode {
            if Date().timeIntervalSince(lastDisconnectBeepAt) > 2.5 {
                AudioServicesPlaySystemSound(1005)
                lastDisconnectBeepAt = Date()
            }
            statusMessage = "警告：萃取中蓝牙连接断开！App 无法下发停萃，请立即按咖啡机机身停止按键！"
            return
        }

        let elapsed = Date().timeIntervalSince(shotStartDate)
        let yield = max(0, scale.weight - scaleBaselineG)
        liveYieldG = yield

        if scale.hasFresh || m.telemetryAgeSeconds < 2 {
            let s = BrewSample(seq: shotSamples.count, time: elapsed, machineTime: t.elapsedSeconds,
                               pressure: t.pressureBar, flow: t.flowMlS,
                               weight: yield, volume: t.volumeMl,
                               temp: t.brewTempC)
            shotSamples.append(s)
            liveSamples = shotSamples
        }

        if m.runStatus == .profile || m.runStatus == .manual || m.runStatus == .freeVariable || t.pressureBar > 0.7 {
            sawBrewActivity = true
        }

        if !stopRequested {
            let targetReached = profileAtShot?.finishKind == .weight && scale.hasFresh && yield >= (targetFinishG - app.settings.preDripCompensation)
            let ceilingReached = uploadUsedVolumeCeiling && t.volumeMl >= app.settings.volumeCeilingMl * 0.98
            let timeCap = elapsed >= hardMaxShotSeconds
            if t.isWaterAlarm {
                stopRequested = true
                abortBatchOnFinish = true
                statusMessage = "触发缺水/水位报警，正在紧急停萃…"
                Task { await self.stopBrewEmergency() }
            } else if targetReached {
                stopRequested = true
                Task { [weak self] in
                    guard let self else { return }
                    do { try await self.app?.machine.stopBrewing() } catch { }
                }
            } else if timeCap || ceilingReached {
                stopRequested = true
                statusMessage = timeCap ? "达到最大萃取时间保护上限，正在停萃…" : "达到流量安全上限，正在停萃…"
                Task { [weak self] in try? await self?.app?.machine.stopBrewing() }
            }

            if t.pressureBar > 13.0 { highPressureStrikes += 1 } else { highPressureStrikes = 0 }
            if highPressureStrikes >= 4 && !stopRequested {
                stopRequested = true
                abortBatchOnFinish = true
                statusMessage = "压力异常飙升保护触发，正在停萃…"
                AudioServicesPlaySystemSound(1005)
                Task { [weak self] in try? await self?.app?.machine.stopBrewing() }
            }
        }

        if sawBrewActivity && m.runStatus == .idle && t.pressureBar < 0.8 {
            idleTicks += 1
        } else if !sawBrewActivity && elapsed > 6 && m.runStatus == .idle {
            // 极短程序或点动后立即结束
            idleTicks += 1
        } else {
            idleTicks = 0
        }

        if idleTicks >= 4 {
            completeCurrentShot()
        }
    }

    private func completeCurrentShot() {
        guard let app, let profile = profileAtShot else { return }
        phase = .completed // 防重入，稍后再切到反馈态
        let end = Date()
        let samples = shotSamples
        let lastWeight = samples.last?.weight ?? liveYieldG
        let duration = samples.last?.time ?? Date().timeIntervalSince(shotStartDate)
        let pressures = samples.map { $0.pressure }
        let flows = samples.map { $0.flow }
        let peakP = pressures.max() ?? app.machine.telemetry.pressureBar
        let avgP = pressures.isEmpty ? peakP : pressures.reduce(0, +) / Double(pressures.count)
        let peakF = flows.max() ?? 0

        let shot = ShotRecord(
            startedAt: shotStartDate, endedAt: end, profileId: profile.id, profileName: profile.name,
            profileSnapshot: profile, beanName: bean.beanName, doseG: bean.doseG,
            targetYieldG: targetFinishG, measuredYieldG: max(0, lastWeight.rounded(toPlaces: 1)),
            durationS: max(0.1, (duration * 10).rounded() / 10),
            peakPressure: (peakP * 10).rounded() / 10, avgPressure: (avgP * 10).rounded() / 10,
            peakFlow: (peakF * 100).rounded() / 100, samples: samples,
            notes: "闭环第 \(currentIteration) 杯 · \(scaleBaselineMethod)", isMock: app.machine.isMockMode
        )
        app.addShot(shot)
        lastCompletedShotID = shot.id
        completedInBatch += 1
        stopRequested = false
        stopInFlight = false

        if abortBatchOnFinish {
            phase = .completed
            statusMessage = "闭环已安全结束，本杯已记录（液重 \(String(format: "%.1f", shot.measuredYieldG))g，时长 \(String(format: "%.1f", shot.durationS))s）。可前往「记录」补充口味评价。"
        } else {
            phase = .awaitingFeedback
            statusMessage = "本杯完成：液重 \(String(format: "%.1f", shot.measuredYieldG))g / 目标 \(String(format: "%.0f", shot.targetYieldG))g，用时 \(String(format: "%.1f", shot.durationS))s。请选择口味标签生成下一杯。"
        }
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let f = pow(10.0, Double(places))
        return (self * f).rounded() / f
    }
}
