// Extraction full-screen lock & 4-metric HUD pattern adapted from OpenHOYI
// MainActivity extractionVisible / extraction_nav_locked + native-light-concept (GPL-2.0).
import SwiftUI
import OpenDATACore

struct BrewPreparationSheet: View {
    var profile: BrewProfile

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var scale: DirectScaleManager
    @Environment(\.dismiss) private var dismiss

    @State private var autoSetTemp = true
    @State private var isStarting = false
    @State private var errorText: String? = nil
    @State private var stageText = ""

    private var hasFreshScale: Bool {
        (scale.isConnected && (scale.sampleAgeSeconds ?? 999) < 4) ||
        (machine.isConnected && machine.integrationFlags.scaleBridge && machine.telemetry.volumeMl >= 0)
    }

    private var weightNow: Double {
        (scale.isConnected && (scale.sampleAgeSeconds ?? 999) < 4) ? scale.weightG : machine.telemetry.weightG
    }

    private var checks: [SafetyCheck] {
        SafetyGate.evaluate(
            snapshot: SafetySnapshot(
                isConnected: machine.isConnected, isReady: machine.isReady, status: machine.runStatus,
                errorCode: machine.telemetry.errorCode, brewTempC: machine.telemetry.brewTempC,
                targetBrewTempC: machine.config.brewTempTarget, brewBoilerEnabled: machine.config.brewBoilerEnabled,
                pressureBar: machine.telemetry.pressureBar, telemetryAgeS: machine.telemetryAgeSeconds,
                hasFreshScale: hasFreshScale, scaleAgeS: scale.sampleAgeSeconds ?? 999,
                scaleWeightG: weightNow, profileUploaded: true, readbackVerified: true
            ),
            profile: profile,
            autonomy: .l2SemiAuto,
            requireReadback: false,
            maxPressureCap: model.settings.maxAutoPressure,
            brewTempToleranceC: model.settings.brewTempTolerance
        )
    }

    private var blockingErrors: [SafetyCheck] {
        checks.filter { c in
            if c.passed || !c.blocking { return false }
            if autoSetTemp && (c.title.contains("锅炉") || c.title.contains("温度") || c.title.contains("水温")) { return false }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(profile.name).font(.title2.bold()).foregroundStyle(Theme.ink)
                        Text(profile.notes.isEmpty ? profile.roastTag : profile.notes).font(.subheadline).foregroundStyle(Theme.muted)
                        HStack(spacing: 14) {
                            metricPill("温度", "\(profile.brewTempC)°C")
                            metricPill(profile.finishKind == .weight ? "目标液重" : "目标水量", "\(Int(profile.finishValue))\(profile.finishKind == .weight ? "g" : "mL")")
                            metricPill("阶段", "\(profile.stages.count)")
                        }
                        StageTargetChart(profile: profile, height: 150)
                    }
                    .cardStyle()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("萃取前检查").font(.headline)
                        ForEach(checks) { c in
                            HStack(spacing: 8) {
                                Image(systemName: c.passed ? "checkmark.circle.fill" : (c.blocking ? "xmark.octagon.fill" : "info.circle.fill"))
                                    .foregroundStyle(c.passed ? Theme.readyGreen : (c.blocking ? Theme.stopRed : Color.orange))
                                Text(c.title).font(.subheadline.bold())
                                Spacer()
                                Text(c.detail).font(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.trailing).lineLimit(2)
                            }
                        }
                    }
                    .cardStyle()

                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("启动前将冲泡锅炉设为 \(profile.brewTempC)°C（当前 \(machine.config.brewTempTarget)°C）", isOn: $autoSetTemp)
                            .tint(Theme.accent(model.settings.accentName)).font(.subheadline)
                        HStack {
                            Text("粉量准备：\(Int(model.settings.preparedDoseG)) g").font(.subheadline)
                            Spacer()
                            if let b = model.preparedBean {
                                Text(b.name).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                            }
                        }
                        Text(hasFreshScale ? "液重来源：直连秤或机身秤桥已连接，终点保护可用。" : "提示：未检测到可用电子秤读数，按液重结束将依赖机身设定或分段时长保护；未配秤机型可手动提前按停。")
                            .font(.caption2).foregroundStyle(Theme.muted)
                    }
                    .cardStyle()

                    if let errorText {
                        Text(errorText).font(.caption).foregroundStyle(Theme.dangerRed)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Theme.warningBg).clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    Button(action: startBrew) {
                        HStack(spacing: 8) {
                            if isStarting { ProgressView().tint(.white) }
                            Text(isStarting ? (stageText.isEmpty ? "正在下发曲线…" : stageText) : "下发曲线并启动萃取").font(.headline.bold())
                        }
                        .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(canStart ? Theme.accent(model.settings.accentName) : Color.gray.opacity(0.4))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canStart)

                    Text("启动前请确认已放好把手与接液杯。萃取过程中底部导航将锁定，随时可按底部红色大键无确认立即停萃。")
                        .font(.caption2).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                }
                .padding(16)
            }
            .background(Theme.pageBg(for: .light))
            .navigationTitle("萃取准备")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(isStarting) } }
            .interactiveDismissDisabled(isStarting)
        }
    }

    private var canStart: Bool { machine.isConnected && !isStarting && blockingErrors.isEmpty }

    private func metricPill(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(Theme.muted)
            Text(value).font(.subheadline.bold()).foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(8).background(Theme.softCard).clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func startBrew() {
        guard canStart else { return }
        isStarting = true
        errorText = nil
        stageText = "准备中"
        Task { @MainActor in
            do {
                if autoSetTemp && machine.config.brewTempTarget != profile.brewTempC {
                    stageText = "设定水温 \(profile.brewTempC)°C"
                    try await machine.setBrewTemperature(profile.brewTempC)
                }
                stageText = "下发曲线并校验回执"
                try await machine.startProfileBrew(profile)
                model.selectedProfileID = profile.id
                model.touchRecentProfile(profile.id)
                model.recordEvent("brew.started", profile.name)
                dismiss()
                model.isExtractionVisible = true
            } catch {
                isStarting = false
                errorText = "启动未完成：\(error.localizedDescription)。曲线未确认回执时机器不会自动开泵；若机器已意外出水请立即点下方停止。"
            }
        }
    }
}

struct ExtractionRunningView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var scale: DirectScaleManager

    @State private var startedAt = Date()
    @State private var sawRunning = false
    @State private var finished = false
    @State private var completedShot: ShotRecord? = nil
    @State private var reviewText = ""
    @State private var isReviewLoading = false
    @State private var stopping = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
            let elapsed = max(0, timeline.date.timeIntervalSince(startedAt))
            VStack(spacing: 12) {
                headerRow
                metricCards(elapsed: elapsed)
                chartCard
                if finished { reviewPanel } else { liveStatusStrip }
                Spacer(minLength: 0)
                stopOrReturnButtons
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.pageBg(for: .light))
        }
        .onReceive(NotificationCenter.default.publisher(for: .opendataShotCompleted)) { note in
            if let shot = note.userInfo?["shot"] as? ShotRecord {
                completedShot = shot
                finished = true
                reviewText = shot.aiReview
                if reviewText.isEmpty && model.ai.hasAPIKey {
                    Task { await triggerReview(for: shot) }
                }
            }
        }
        .task {
            while !Task.isCancelled && !finished {
                try? await Task.sleep(nanoseconds: 400_000_000)
                let elapsed = Date().timeIntervalSince(startedAt)
                if machine.isBrewingLikeState || machine.telemetry.pressureBar > 1.2 { sawRunning = true }
                // Fallback completion when machine returns to idle after a real run and pump settled
                if sawRunning && elapsed > 8 && machine.runStatus == .idle && machine.telemetry.pressureBar < 0.6 {
                    finished = true
                    let s = model.shots.first(where: { $0.startedAt.timeIntervalSince(startedAt) > -10 })
                    completedShot = s
                    if let s {
                        reviewText = s.aiReview
                        if reviewText.isEmpty && model.ai.hasAPIKey { await triggerReview(for: s) }
                    } else {
                        reviewText = "本次萃取未收到完整采样归档（短杯或外部手动机冲），可到「历史」查看已有记录。"
                    }
                }
            }
        }
    }

    private var headerRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(finished ? "本杯已完成" : (machine.runStatus == .manualBrew ? "手动萃取中" : "正在萃取"))
                    .font(.title2.bold()).foregroundStyle(Theme.ink)
                Text("曲线：\(model.selectedProfile.name) · 底部导航已锁定")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
            Spacer()
            Text(machine.isMockMode ? "演示" : "DATA-S")
                .font(.caption.bold()).foregroundStyle(Theme.accent(model.settings.accentName))
                .padding(.horizontal, 10).padding(.vertical, 5).background(Theme.selectedSoft).clipShape(Capsule())
        }
    }

    private func metricCards(elapsed: Double) -> some View {
        let t = machine.telemetry
        let timeStr = String(format: "%02d:%02d", Int(elapsed) / 60, Int(elapsed) % 60)
        let targetSec = Int(model.selectedProfile.totalDuration)
        let timeSub = finished ? "\(targetSec)s 目标" : String(format: "%02d:%02d 目标", targetSec / 60, targetSec % 60)
        let w = scale.isConnected ? scale.weightG : t.weightG
        return HStack(spacing: 8) {
            hudCard("萃取时间", timeStr, timeSub, Color(hex: 0x28916B))
            hudCard("实时压力", String(format: "%.1f bar", t.pressureBar), "峰值 \(String(format: "%.1f", model.liveCurveSamples.map { $0.pressure }.max() ?? t.pressureBar))", Color(hex: 0x3066D1))
            hudCard("实时液重", String(format: "%.1f g", w), scale.isConnected ? "直连秤" : "机器/无秤", Color(hex: 0xCC7027))
            hudCard("萃取温度", String(format: "%.1f°", t.brewTempC), "目标 \(machine.config.brewTempTarget)°C", Color(hex: 0xB4414C))
        }
    }

    private func hudCard(_ title: String, _ value: String, _ sub: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 10)).foregroundStyle(Theme.muted).lineLimit(1)
            Text(value).font(.system(size: 18, weight: .bold, design: .rounded)).foregroundStyle(color).minimumScaleFactor(0.7).lineLimit(1)
            Text(sub).font(.system(size: 9)).foregroundStyle(Theme.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(10)
        .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border, lineWidth: 1))
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                legendDot("压力 bar", Color(hex: 0x3066D1))
                legendDot("重量 g", Color(hex: 0x28916B))
                legendDot("流量 ml/s", Color(hex: 0x006B64))
                legendDot("目标压力", Color(hex: 0x3066D1).opacity(0.4))
            }
            .font(.caption2)
            CurveChartView(
                profile: model.selectedProfile,
                samples: model.liveCurveSamples,
                showTargets: true, showWeight: true, compact: false, height: 250,
                overlayProfile: model.selectedProfile
            )
            if model.liveCurveSamples.isEmpty {
                Text("正在等待第一笔 BLE 遥测采样（约 0.25–1 秒一次）…").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .cardStyle()
    }

    private func legendDot(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 4) { Circle().fill(color).frame(width: 8, height: 8); Text(title).foregroundStyle(Theme.muted) }
    }

    private var liveStatusStrip: some View {
        HStack {
            Circle().fill(Theme.readyGreen).frame(width: 8, height: 8)
            Text(sawRunning ? "泵正在运行 · 采样点 \(model.liveCurveSamples.count)" : "等待机器泵启动/状态同步…")
                .font(.caption).foregroundStyle(Theme.mutedInk(for: .light))
            Spacer()
            if stopping { ProgressView().scaleEffect(0.8) }
        }
    }

    private var reviewPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("AI 咖啡师评价").font(.headline).foregroundStyle(Theme.ink)
                Spacer()
                if isReviewLoading { ProgressView().scaleEffect(0.8) }
            }
            if reviewText.isEmpty && !isReviewLoading {
                Text("尚未生成 AI 评价（可在设置中填入 DeepSeek API Key，或手动开启自动复盘）。").font(.caption).foregroundStyle(Theme.muted)
            } else if !reviewText.isEmpty {
                Text(reviewText).font(.subheadline).foregroundStyle(Theme.ink).lineLimit(12)
            }
            if let shot = completedShot {
                HStack(spacing: 12) {
                    ForEach(TasteFeedback.quickTags.prefix(4), id: \.self) { tag in
                        Button { model.updateShotFeedback(id: shot.id, tags: [tag], note: shot.notes) } label: {
                            Text(tag).font(.caption2).padding(.horizontal, 8).padding(.vertical, 4)
                                .background(shot.tasteTags.contains(tag) ? Theme.selectedSoft : Theme.softCard).clipShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .cardStyle()
    }

    private var stopOrReturnButtons: some View {
        VStack(spacing: 10) {
            if !finished {
                // OpenHOYI rule: zero-confirmation emergency stop, never disabled by busy flags.
                Button {
                    stopping = true
                    Task { @MainActor in
                        try? await machine.stopBrewing()
                        stopping = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "stop.fill").font(.system(size: 20))
                        Text("立即停止萃取").font(.system(size: 20, weight: .heavy))
                    }
                    .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(Theme.stopRed).clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(color: Theme.stopRed.opacity(0.35), radius: 10, y: 4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("立即停止萃取")

                Button("结束并返回首页") { finishManually() }
                    .font(.caption).foregroundStyle(Theme.muted)
            } else {
                Button { model.isExtractionVisible = false } label: {
                    Text("返回首页").font(.headline.bold()).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 14).background(Theme.accent(model.settings.accentName)).clipShape(RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain)
                Button("再来一杯相同曲线") {
                    model.isExtractionVisible = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { model.brewPrepProfile = model.selectedProfile }
                }
                .font(.subheadline).foregroundStyle(Theme.accent(model.settings.accentName))
            }
        }
    }

    private func finishManually() {
        Task { @MainActor in
            if machine.isBrewingLikeState || machine.telemetry.pressureBar > 1.0 { try? await machine.stopBrewing() }
            finished = true
            let s = model.shots.first(where: { $0.startedAt.timeIntervalSince(startedAt) > -10 })
            completedShot = s
            if let s { reviewText = s.aiReview }
        }
    }

    private func triggerReview(for shot: ShotRecord) async {
        guard !isReviewLoading else { return }
        isReviewLoading = true
        defer { isReviewLoading = false }
        if let text = await model.requestAIReview(for: shot) {
            reviewText = text
            model.updateShotReview(id: shot.id, text: text)
        }
    }
}

struct ManualControlSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @Environment(\.dismiss) private var dismiss

    @State private var tab = 0
    @State private var manualSeconds: Double = 30
    @State private var manualBar: Double = 9.0
    @State private var freeMode: StagePriority = .pressure
    @State private var freeTarget: Double = 6.0
    @State private var grindSize: Int = 240
    @State private var grindRPM: Int = 500
    @State private var confirmText: String? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Picker("模式", selection: $tab) {
                    Text("定压萃取").tag(0)
                    Text("自由变压/流").tag(1)
                    Text("磨豆机").tag(2)
                }
                .pickerStyle(.segmented)

                if tab == 0 {
                    VStack(spacing: 16) {
                        Text("手动定压萃取").font(.headline)
                        VStack(alignment: .leading) {
                            Text("时长：\(Int(manualSeconds)) 秒").font(.subheadline.bold())
                            Slider(value: $manualSeconds, in: 5...120, step: 1)
                        }
                        VStack(alignment: .leading) {
                            Text("压力：\(String(format: "%.1f", manualBar)) bar").font(.subheadline.bold())
                            Slider(value: $manualBar, in: 1...model.settings.maxAutoPressure, step: 0.2)
                        }
                        Button("开始定压萃取") {
                            confirmText = "将在咖啡机上以 \(String(format: "%.1f", manualBar)) bar 运行 \(Int(manualSeconds)) 秒"
                        }
                        .buttonStyle(.borderedProminent).tint(Theme.accent(model.settings.accentName)).frame(maxWidth: .infinity)
                    }.cardStyle()
                } else if tab == 1 {
                    VStack(spacing: 16) {
                        Text("自由变压 / 变流").font(.headline)
                        Picker("控制维度", selection: $freeMode) {
                            Text("压力优先 (bar)").tag(StagePriority.pressure)
                            Text("流量优先 (ml/s)").tag(StagePriority.flow)
                        }.pickerStyle(.segmented)
                        .onChange(of: freeMode) { m in freeTarget = m == .pressure ? 6.0 : 3.0 }
                        VStack(alignment: .leading) {
                            Text("目标值：\(String(format: "%.2f", freeTarget)) \((freeMode == .pressure ? "bar" : "ml/s"))").font(.subheadline.bold())
                            Slider(value: $freeTarget, in: freeMode == .pressure ? 0.5...(model.settings.maxAutoPressure) : 0.5...7.0, step: 0.1) { _, editing in
                                if !editing && machine.runStatus == .freeVariable {
                                    model.runAsyncAction("更新自由目标") { try await machine.updateFreeVariableTarget(mode: freeMode, target: freeTarget) }
                                }
                            }
                        }
                        if machine.runStatus == .freeVariable {
                            Button("停止自由萃取") { model.runAsyncAction("停止") { try await machine.stopBrewing() } }
                                .buttonStyle(.borderedProminent).tint(Theme.stopRed)
                        } else {
                            Button("启动自由模式") { model.runAsyncAction("自由模式启动") { try await machine.startFreeVariable(mode: freeMode, target: freeTarget) } }
                                .buttonStyle(.borderedProminent).tint(Theme.accent(model.settings.accentName))
                                .disabled(!machine.isConnected)
                        }
                    }.cardStyle()
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("研磨联动（磨豆机）").font(.headline)
                        if machine.connectedGrinderName != nil || machine.isMockMode {
                            Text("已连接磨豆机：\(machine.connectedGrinderName ?? "演示磨豆机")").font(.subheadline).foregroundStyle(Theme.muted)
                            VStack(alignment: .leading) {
                                Text("研磨刻度：\(grindSize)（越小越细）").font(.subheadline.bold())
                                Slider(value: Binding(get: { Double(grindSize) }, set: { grindSize = Int($0) }), in: 0...600, step: 5)
                            }
                            VStack(alignment: .leading) {
                                Text("转速：\(grindRPM) RPM").font(.subheadline.bold())
                                Slider(value: Binding(get: { Double(grindRPM) }, set: { grindRPM = Int($0) }), in: 200...1000, step: 50)
                            }
                            Button("研磨单份剂量") {
                                model.runAsyncAction("研磨启动") { try await machine.runSingleDoseGrinder(size: grindSize, rpm: grindRPM) }
                            }
                            .buttonStyle(.borderedProminent).tint(Theme.accent(model.settings.accentName))
                            .disabled(!machine.isMockMode && machine.grinderStanding == nil)
                            Text("真机要求磨豆机处于待机状态（grinderStanding 可读）且桥接已连接。连接方法在「设置 → 磨豆机桥接」。")
                                .font(.caption2).foregroundStyle(Theme.muted)
                        } else {
                            Text("尚未连接磨豆机").font(.subheadline).foregroundStyle(Theme.muted)
                            Button("去连接磨豆机") { machine.setGrinderBridgeEnabled(true); machine.scanMachineGrinders() }
                                .buttonStyle(.bordered).tint(Theme.accent(model.settings.accentName))
                        }
                    }.cardStyle()
                }
                Spacer()
            }
            .padding(16)
            .background(Theme.pageBg(for: .light))
            .navigationTitle("手动与设备控制")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .alert("确认启动手动萃取", isPresented: Binding(get: { confirmText != nil }, set: { if !$0 { confirmText = nil } })) {
                Button("取消", role: .cancel) { confirmText = nil }
                Button("开始", role: .destructive) {
                    confirmText = nil
                    let ok = model.runAsyncAction("手动定压启动") { try await machine.startManualBrew(timeS: manualSeconds, pressureBar: manualBar) }
                    _ = ok
                    dismiss()
                    model.isExtractionVisible = true
                }
            } message: { Text(confirmText ?? "") }
        }
    }
}
