import Foundation
import SwiftUI
import OpenDATACore

struct ProposedProfile: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var profile: BrewProfile
    var reason: String
    var grindAdvice: String
    var source: String
    var createdAt: Date = Date()
}

@MainActor
final class AppModel: ObservableObject {
    @Published var settings: AppSettings {
        didSet {
            LocalStore.save(settings, file: "settings.json")
            applySettingsToChildren()
        }
    }
    @Published var userProfiles: [BrewProfile] {
        didSet { LocalStore.save(userProfiles, file: "user_profiles.json") }
    }
    @Published var shots: [ShotRecord] {
        didSet { LocalStore.save(shots, file: "shots.json") }
    }
    @Published var proposals: [ProposedProfile] {
        didSet { LocalStore.save(proposals, file: "proposals.json") }
    }
    @Published var selectedProfileID: UUID {
        didSet { UserDefaults.standard.set(selectedProfileID.uuidString, forKey: "selectedProfileID") }
    }

    @Published var toastText: String?
    @Published var isActionBusy = false
    @Published var liveCurveSamples: [BrewSample] = []

    // OpenHOYI-aligned state: bean inventory, unified proposal inbox, extraction overlay, native editors
    @Published var beanBatches: [BeanBatch] = []
    @Published var beanLedger: [BeanLedgerEntry] = []
    @Published var inboxProposals: [InboxProposal] = []
    @Published var isAIChatPresented = false
    @Published var isExtractionVisible = false
    @Published var extractionSessionID: UUID = UUID()
    @Published var brewPrepProfile: BrewProfile? = nil
    @Published var editorLaunch: EditorLaunch? = nil
    @Published var beanFormDraft: BeanBatch? = nil
    @Published var reviewDraftLaunch: ReviewDraftLaunch? = nil
    @Published var inboxSheetPresented = false
    @Published var eventLog: [String] = []

    let machine = MachineManager()
    let scale = DirectScaleManager()
    let grinder = DirectGrinderManager()
    let ai = AIAssistant()
    let mcp = LocalMCPServer()
    let closedLoop: ClosedLoopController

    private var toastGeneration = 0
    private var trackerTask: Task<Void, Never>?

    // 非闭环路径（首页手动/直接萃取）自动曲线追踪
    private var trackerActive = false
    private var trackerSamples: [BrewSample] = []
    private var trackerStart = Date()
    private var trackerIdleTicks = 0
    private var trackerBaselineWeight = 0.0
    private var trackerProfile: BrewProfile?
    private var trackerPeakP = 0.0

    init() {
        let loadedSettings = LocalStore.load(AppSettings.self, file: "settings.json", default: AppSettings())
        self.settings = loadedSettings
        self.userProfiles = LocalStore.load([BrewProfile].self, file: "user_profiles.json", default: [])
        self.shots = LocalStore.load([ShotRecord].self, file: "shots.json", default: [])
        self.proposals = LocalStore.load([ProposedProfile].self, file: "proposals.json", default: [])
        if let savedID = UserDefaults.standard.string(forKey: "selectedProfileID").flatMap(UUID.init) {
            self.selectedProfileID = savedID
        } else {
            self.selectedProfileID = BrewProfile.presets[0].id
        }
        self.closedLoop = ClosedLoopController()
        self.beanBatches = LocalStore.load([BeanBatch].self, file: "beans.json", default: [])
        self.beanLedger = LocalStore.load([BeanLedgerEntry].self, file: "bean_ledger.json", default: [])
        self.inboxProposals = LocalStore.load([InboxProposal].self, file: "inbox_proposals.json", default: [])

        ai.app = self
        closedLoop.app = self
        closedLoop.bean = loadedSettings.beanInput
        closedLoop.autonomy = AutonomyLevel(rawValue: loadedSettings.defaultAutonomyRaw) ?? .l2SemiAuto

        wireCallbacks()
        applySettingsToChildren()
        startGlobalShotTracker()
    }

    private func wireCallbacks() {
        machine.onLastPeripheral = { [weak self] id in
            guard let self else { return }
            self.settings.lastPeripheralID = id?.uuidString ?? ""
        }
        machine.onPreferenceChange = { [weak self] in
            guard let self else { return }
            self.settings.isMockMode = self.machine.isMockMode
        }

        grinder.onToast = { [weak self] text in
            self?.showToast(text)
        }

        scale.machineWeightProvider = { [weak machine] in
            guard let machine else { return (0, 0) }
            return (machine.telemetry.weightG, machine.telemetry.flowMlS)
        }

        mcp.toolsProvider = { [weak self] in
            self?.mcpToolDescriptors() ?? []
        }
        mcp.callTool = { [weak self] name, argsDict in
            guard let self else { return "{\"error\":\"App 不可用\"}" }
            let client = (argsDict["_clientName"] as? String) ?? "Open MCP"
            var clean = argsDict
            clean.removeValue(forKey: "_clientName")
            return await self.executeMCPTool(name: name, args: clean, clientName: client).text
        }
    }

    private func applySettingsToChildren() {
        machine.weightSource = settings.weightSource
        machine.formatOverride = settings.profileFormatOverride
        machine.autoReconnect = settings.autoReconnect
        closedLoop.bean = settings.beanInput
    }

    func bootstrapOnAppear() {
        if settings.isMockMode {
            machine.setMockMode(true)
        } else if settings.autoReconnect && !settings.lastPeripheralID.isEmpty {
            machine.reconnectLast(savedIDString: settings.lastPeripheralID)
        }
        if UserDefaults.standard.bool(forKey: "mcpEnabled") { mcp.start(port: settings.mcpPort) }
    }

    var allProfiles: [BrewProfile] {
        let customIDs = Set(userProfiles.map { $0.id })
        return BrewProfile.presets.filter { !customIDs.contains($0.id) } + userProfiles
    }

    var selectedProfile: BrewProfile {
        allProfiles.first(where: { $0.id == selectedProfileID }) ?? BrewProfile.presets[0]
    }


    func openExtraction(profile: BrewProfile) {
        selectedProfileID = profile.id
        touchRecentProfile(profile.id)
        brewPrepProfile = nil
        extractionSessionID = UUID()
        isExtractionVisible = true
    }

    func showToast(_ text: String) {
        toastGeneration += 1
        let gen = toastGeneration
        toastText = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let self, self.toastGeneration == gen else { return }
            self.toastText = nil
        }
    }

    func runAsyncAction(_ label: String, successText: String? = nil, action: @escaping () async throws -> Void) {
        guard !isActionBusy else { return }
        isActionBusy = true
        Task { [weak self] in
            guard let self else { return }
            do {
                try await action()
                self.isActionBusy = false
                if let successText { self.showToast(successText) }
            } catch {
                self.isActionBusy = false
                self.machine.log("\(label)失败：\(error.localizedDescription)")
                self.showToast("\(label)失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - 曲线库

    func toggleFavorite(_ id: UUID) {
        let key = id.uuidString
        if settings.favorites.contains(key) { settings.favorites.removeAll { $0 == key } }
        else { settings.favorites.append(key) }
    }

    func isFavorite(_ id: UUID) -> Bool { settings.favorites.contains(id.uuidString) }

    func saveUserProfile(_ profile: BrewProfile, select: Bool = true) {
        var p = profile
        p.updatedAt = Date()
        if let idx = userProfiles.firstIndex(where: { $0.id == p.id }) {
            userProfiles[idx] = p
        } else {
            if BrewProfile.presets.contains(where: { $0.id == p.id }) { p.id = UUID() }
            userProfiles.append(p)
        }
        if select { selectedProfileID = p.id }
        recordEvent("curve.saved", p.name)
        showToast("已保存曲线「\(p.name)」")
    }

    func deleteUserProfile(id: UUID) {
        userProfiles.removeAll { $0.id == id }
        if selectedProfileID == id { selectedProfileID = allProfiles.first?.id ?? BrewProfile.presets[0].id }
    }

    func importProfileData(_ data: Data) {
        do {
            var p = try ProfileShareCodec.decode(data)
            if allProfiles.contains(where: { $0.id == p.id }) { p.id = UUID() }
            let issues = ProfileCompiler.validationErrors(p)
            guard issues.isEmpty else { showToast("导入曲线参数有误：\(issues.first ?? "")"); return }
            p.isAI = false
            saveUserProfile(p, select: true)
        } catch {
            showToast("无法识别 JSON 曲线：\(error.localizedDescription)")
        }
    }

    func profileFileURL(_ profile: BrewProfile) -> URL? {
        guard let data = try? ProfileShareCodec.encode(profile) else { return nil }
        return try? LocalStore.writeTemp(data, filename: "\(profile.name)-\(Int(Date().timeIntervalSince1970)).json")
    }

    @discardableResult
    func acceptProposal(_ proposal: ProposedProfile) -> BrewProfile {
        var p = proposal.profile
        if allProfiles.contains(where: { $0.id == p.id }) { p.id = UUID() }
        p.isAI = true
        saveUserProfile(p, select: true)
        proposals.removeAll { $0.id == proposal.id }
        return p
    }

    func dismissProposal(_ proposal: ProposedProfile) {
        proposals.removeAll { $0.id == proposal.id }
    }

    // MARK: - 历史记录

    func addShot(_ shot: ShotRecord) {
        shots.insert(shot, at: 0)
        if shots.count > 400 { shots = Array(shots.prefix(400)) }
        if settings.autoReviewAfterShot && ai.hasAPIKey {
            Task { [weak self] in
                guard let self else { return }
                if let text = try? await self.ai.reviewShot(shot) { self.updateShotReview(id: shot.id, text: text) }
            }
        }
    }

    func updateShotFeedback(id: UUID, tags: [String], note: String) {
        guard let i = shots.firstIndex(where: { $0.id == id }) else { return }
        shots[i].tasteTags = tags
        shots[i].notes = note
    }

    func updateShotReview(id: UUID, text: String) {
        guard let i = shots.firstIndex(where: { $0.id == id }) else { return }
        shots[i].aiReview = text
    }

    func updateShotMeta(id: UUID, yield: Double? = nil, rating: Int? = nil, tags: [String]? = nil, notes: String? = nil) {
        guard let i = shots.firstIndex(where: { $0.id == id }) else { return }
        if let yield { shots[i].measuredYieldG = yield }
        if let rating { shots[i].rating = rating }
        if let tags { shots[i].tasteTags = tags }
        if let notes { shots[i].notes = notes }
    }

    func deleteShot(id: UUID) { shots.removeAll { $0.id == id } }

    func exportShotsCSVURL() -> URL? {
        var lines = ["时间,曲线,豆子,粉量g,目标液重g,液重g,粉水比,时长s,峰值压力bar,平均压力bar,峰值流量ml/s,评分,标签,备注"]
        let fmt = ISO8601DateFormatter()
        for s in shots.reversed() {
            let cols = [fmt.string(from: s.startedAt), s.profileName, s.beanName, String(format: "%.1f", s.doseG),
                        String(format: "%.1f", s.targetYieldG), String(format: "%.1f", s.measuredYieldG), s.ratioText,
                        String(format: "%.1f", s.durationS), String(format: "%.2f", s.peakPressure),
                        String(format: "%.2f", s.avgPressure), String(format: "%.2f", s.peakFlow),
                        String(s.rating), s.tasteTags.joined(separator: "|"), s.notes]
            let escaped = cols.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
            lines.append(escaped.joined(separator: ","))
        }
        return try? LocalStore.writeTemp(Data(("\u{FEFF}" + lines.joined(separator: "\n")).utf8), filename: "OpenDATA-萃取历史.csv")
    }

    // MARK: - 非闭环萃取自动追踪

    private func currentCupScaleWeight() -> Double {
        if scale.isConnected { return scale.weightG }
        return machine.telemetry.weightG
    }

    private func startGlobalShotTracker() {
        trackerTask?.cancel()
        trackerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 200_000_000)
                self?.tickGlobalShotTracker()
            }
        }
    }

    private func tickGlobalShotTracker() {
        guard machine.isConnected, machine.isReady else {
            trackerActive = false
            return
        }
        let clPhase = closedLoop.phase
        if clPhase == .extracting || clPhase == .taring {
            if trackerActive { trackerActive = false }
            if clPhase == .extracting { liveCurveSamples = closedLoop.liveSamples }
            return
        }
        let mStatus = machine.runStatus
        let active = mStatus == .profile || mStatus == .manual || mStatus == .freeVariable || machine.telemetry.pressureBar > 0.9
        if active && !trackerActive {
            trackerActive = true
            trackerSamples.removeAll()
            trackerStart = Date()
            trackerIdleTicks = 0
            trackerBaselineWeight = currentCupScaleWeight()
            trackerProfile = machine.uploadedWorkingProfile ?? selectedProfile
            trackerPeakP = 0
        }
        guard trackerActive else { return }

        let t = machine.telemetry
        let elapsed = Date().timeIntervalSince(trackerStart)
        let w = max(0, currentCupScaleWeight() - trackerBaselineWeight)
        trackerSamples.append(BrewSample(seq: trackerSamples.count, time: elapsed, machineTime: t.elapsedSeconds,
                                         pressure: t.pressureBar, flow: t.flowMlS, weight: w, volume: t.volumeMl, temp: t.brewTempC))
        liveCurveSamples = trackerSamples
        trackerPeakP = max(trackerPeakP, t.pressureBar)

        if mStatus == .idle && t.pressureBar < 0.7 { trackerIdleTicks += 1 } else { trackerIdleTicks = 0 }
        if trackerIdleTicks >= 5 && elapsed > 2 {
            trackerActive = false
            let p = trackerProfile ?? selectedProfile
            let pressures = trackerSamples.map { $0.pressure }
            let avgP = pressures.isEmpty ? trackerPeakP : pressures.reduce(0, +) / Double(pressures.count)
            let yield = w.rounded()
            let duration = (elapsed * 10).rounded() / 10
            let name = mStatus == .manual ? "手动萃取" : p.name
            let shot = ShotRecord(startedAt: trackerStart, endedAt: Date(), profileId: p.id, profileName: name,
                                  profileSnapshot: p, beanName: preparedBean?.name ?? settings.beanInput.beanName, doseG: preparedBean != nil ? settings.preparedDoseG : settings.beanInput.doseG,
                                  targetYieldG: p.finishKind == .weight ? p.finishValue : 0,
                                  measuredYieldG: yield, durationS: max(0.1, duration), peakPressure: trackerPeakP,
                                  avgPressure: avgP, peakFlow: trackerSamples.map { $0.flow }.max() ?? 0,
                                  samples: trackerSamples, isMock: machine.isMockMode)
            addShot(shot)
            recordEvent("shot.completed", "\(shot.profileName) · \(String(format: "%.1f", shot.measuredYieldG))g")
            if settings.autoReviewAfterShot && !shot.isMock && shot.samples.count >= 10 {
                let sid = shot.id
                Task { [weak self] in
                    guard let self, let text = await self.requestAIReview(for: shot) else { return }
                    self.updateShotReview(id: sid, text: text)
                }
            }
        }
    }

    // MARK: - 工具与 MCP 共享执行器

    func executeTool(name: String, argumentsJSON: String) async -> String {
        let argsData = Data(argumentsJSON.utf8)
        let args = (try? JSONSerialization.jsonObject(with: argsData) as? [String: Any]) ?? [:]

        switch name {
        case "get_machine_status":
            let obj: [String: Any] = [
                "connected": machine.isConnected, "ready": machine.isReady, "mockMode": machine.isMockMode,
                "deviceName": machine.connectedDeviceName, "runStatus": machine.runStatus.rawValue, "runStatusLabel": machine.runStatus.label,
                "brewTempC": r1(machine.telemetry.brewTempC), "targetBrewTempC": machine.config.brewTempTarget,
                "steamTempC": r1(machine.telemetry.steamTempC), "targetSteamTempC": machine.config.steamTempTarget,
                "brewBoilerEnabled": machine.config.brewBoilerEnabled, "steamBoilerEnabled": machine.config.steamBoilerEnabled,
                "pressureBar": r1(machine.telemetry.pressureBar), "flowMlS": r1(machine.telemetry.flowMlS),
                "pumpVolumeMl": machine.telemetry.volumeMl, "scaleWeightG": r1(machine.telemetry.weightG),
                "scale1415G": r1(machine.telemetry.weight1415G), "scale1412G": r1(machine.telemetry.weight1412G),
                "machineScaleConnected": machine.connectedScaleName as Any, "directScaleConnected": scale.isConnected,
                "directScaleWeightG": r1(scale.weightG), "errorCode": machine.telemetry.errorCode,
                "errorText": machine.telemetry.errorText as Any, "firmware": machine.firmwareVersion as Any,
                "profileFormat": machine.effectiveFormat.rawValue, "lastUploadSummary": machine.lastUploadSummary,
                "lastUploadVerified": machine.lastUploadVerified
            ]
            return dictString(obj)

        case "list_profiles":
            let arr: [[String: Any]] = allProfiles.prefix(50).map { p in
                [
                    "id": p.id.uuidString, "name": p.name, "roastTag": p.roastTag, "brewTempC": p.brewTempC,
                    "finishKind": p.finishKind.rawValue, "finishValue": p.finishValue, "stageCount": p.stages.count,
                    "isAI": p.isAI, "summary": p.stages.map { "\($0.label):\($0.priority.rawValue) \($0.duration)s" }.joined(separator: " -> ")
                ]
            }
            return arrayString(arr)

        case "get_profile_detail":
            let idStr = args["id"] as? String
            let found = idStr.flatMap(UUID.init).flatMap { id in allProfiles.first { $0.id == id } } ?? selectedProfile
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            return String(data: (try? encoder.encode(found)) ?? Data(), encoding: .utf8) ?? "{}"

        case "get_shot_history":
            let limit = min(max((args["limit"] as? Int) ?? (Int(args["limit"] as? Double ?? 5)), 1), 20)
            let fmt = ISO8601DateFormatter()
            let arr: [[String: Any]] = shots.prefix(limit).map { s in
                [
                    "id": s.id.uuidString, "time": fmt.string(from: s.startedAt), "profile": s.profileName, "bean": s.beanName,
                    "doseG": s.doseG, "targetYieldG": s.targetYieldG, "measuredYieldG": s.measuredYieldG, "ratio": s.ratioText,
                    "durationS": s.durationS, "peakPressureBar": s.peakPressure, "avgPressureBar": s.avgPressure,
                    "peakFlowMlS": s.peakFlow, "tasteTags": s.tasteTags, "rating": s.rating, "notes": s.notes, "mock": s.isMock
                ]
            }
            return arrayString(arr)

        case "get_shot_curve":
            let idStr = args["id"] as? String
            let shot = idStr.flatMap(UUID.init).flatMap { id in shots.first { $0.id == id } } ?? shots.first
            guard let shot else { return "{\"samples\":[],\"message\":\"暂无历史萃取曲线\"}" }
            let maxPoints = min(max((args["maxPoints"] as? Int) ?? 60, 10), 200)
            let samples = downsample(shot.samples, limit: maxPoints)
            return arrayString(samples.map { s in
                ["time": r1(s.time), "pressureBar": r1(s.pressure), "flowMlS": (s.flow * 100).rounded() / 100,
                 "weightG": r1(s.weight), "tempC": r1(s.temp)]
            })

        case "propose_profile":
            do {
                guard let data = argumentsJSON.data(using: .utf8) else { throw ModbusProtocolError.invalidArgument("空 JSON") }
                let j = try JSONValue.parse(data)
                var p = try ProfileShareCodec.profile(from: j)
                let issues = ProfileCompiler.validationErrors(p)
                guard issues.isEmpty else {
                    return dictString(["ok": false, "validationIssues": issues, "hint": "请修正参数后再次调用 propose_profile"])
                }
                p.isAI = true
                let reason = (args["reason"] as? String) ?? (j["reason"]?.stringValue ?? "")
                let grind = (args["grindAdvice"] as? String) ?? (j["grindAdvice"]?.stringValue ?? "")
                let proposal = ProposedProfile(profile: p, reason: reason, grindAdvice: grind, source: "AI 工具提案")
                proposals.insert(proposal, at: 0)
                return dictString([
                    "ok": true, "proposalId": proposal.id.uuidString, "profileName": p.name,
                    "status": "已进入 App 待确认提案区。请在回复中说明曲线要点，并提示用户点提案卡片上的保存或下发按钮；不要声称已经写入咖啡机。"
                ])
            } catch {
                return dictString(["ok": false, "error": error.localizedDescription])
            }

        case "get_closed_loop_status":
            let cl = closedLoop
            let candidateSummary: [String: Any]? = cl.candidate.map { ["id": $0.id.uuidString, "name": $0.name, "temp": $0.brewTempC, "target": $0.finishValue, "stages": $0.stages.count] }
            var obj: [String: Any] = [
                "armed": cl.phase != .idle, "phase": cl.phase.rawValue, "autonomy": cl.autonomy.rawValue,
                "statusMessage": cl.statusMessage, "iteration": cl.currentIteration, "completedInBatch": cl.completedInBatch,
                "lastUploadVerified": machine.lastUploadVerified, "canStartBySafetyGates": SafetyGate.canStart(cl.checks)
            ]
            obj["candidate"] = candidateSummary ?? NSNull()
            return dictString(obj)

        default:
            return "{\"error\":\"不存在的工具：\(name)\"}"
        }
    }

    @discardableResult
    func testAIConnection() async -> String {
        guard !isActionBusy else { return "当前有任务执行中，请稍后再测试" }
        isActionBusy = true
        defer { isActionBusy = false }
        let providerName = settings.aiProviderShortTitle
        do {
            let reply = try await OpenAICompatibleClient.chat(apiKey: ai.getAPIKey(), baseURL: settings.aiBaseURL,
                                                               model: settings.aiModel, protocolKind: settings.aiProtocolKind,
                                                               initialMessages: [["role": "user", "content": "测试连接，请只回复四个字：连接正常。"]],
                                                               tools: nil, timeout: 30)
            let msg = "\(providerName) 连接成功：\(String(reply.prefix(40)))"
            showToast(msg)
            return msg
        } catch {
            let msg = "\(providerName) 连接失败：\(error.localizedDescription)"
            showToast(msg)
            return msg
        }
    }

    func requestAIReview(for shot: ShotRecord) async -> String? {
        do { return try await ai.reviewShot(shot) }
        catch { showToast("AI 复盘失败：\(error.localizedDescription)"); return nil }
    }

    private func r1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
    private func dictString(_ dict: [String: Any]) -> String {
        // NSNull / Optional 清理
        let clean = dict.mapValues { v -> Any in
            let mirror = Mirror(reflecting: v)
            if mirror.displayStyle == .optional {
                if let child = mirror.children.first { return child.value }
                return NSNull()
            }
            return v
        }
        return String(data: (try? JSONSerialization.data(withJSONObject: clean, options: .sortedKeys)) ?? Data("{}".utf8), encoding: .utf8) ?? "{}"
    }
    private func arrayString(_ arr: [[String: Any]]) -> String {
        String(data: (try? JSONSerialization.data(withJSONObject: arr)) ?? Data("[]".utf8), encoding: .utf8) ?? "[]"
    }
    private func downsample(_ arr: [BrewSample], limit: Int) -> [BrewSample] {
        guard arr.count > limit, limit > 1 else { return arr }
        let step = Double(arr.count - 1) / Double(limit - 1)
        return (0..<limit).map { arr[min(arr.count - 1, Int((Double($0) * step).rounded()))] }
    }
}
