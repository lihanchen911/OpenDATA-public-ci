import Foundation
import CoreBluetooth
import OpenDATACore

@MainActor
final class MachineManager: ObservableObject {
    // 展示与状态
    @Published var centralStateText = "蓝牙初始化中"
    @Published var isScanning = false
    @Published var discovered: [DiscoveredMachine] = []
    @Published var connectedDeviceName: String = "未连接咖啡机"
    @Published var peripheralUUID: UUID?
    @Published var rssi: Int = 0
    @Published var isConnected = false
    @Published var isReady = false
    @Published var runStatus: MachineRunStatus = .unknown
    @Published var telemetry = MachineTelemetry()
    @Published var config = MachineConfig()
    @Published var firmwareVersion: Int?
    @Published var lastPollAt: Date?

    @Published var integrationFlags = 0
    @Published var connectedScaleName: String?
    @Published var foundScaleNames: [String] = []
    @Published var connectedGrinderName: String?
    @Published var foundGrinderNames: [String] = []
    @Published var grinderStanding: Int? = nil
    @Published var grinderOperationStatus: Int?

    @Published var lastUploadSummary = "尚未下发曲线"
    @Published var lastUploadVerified = false
    @Published var lastUploadedProfileID: UUID?
    @Published var uploadedWorkingProfile: BrewProfile?
    @Published var errorBanner: String?
    @Published var logs: [String] = []

    // 可由 AppSettings 同步的偏好
    @Published var isMockMode = false
    @Published var weightSource: WeightRegisterSource = .automatic
    @Published var formatOverride = "auto"
    @Published var autoReconnect = true

    var onLastPeripheral: ((UUID?) -> Void)?
    var onPreferenceChange: (() -> Void)?

    var effectiveFormat: ProfileFormat {
        switch formatOverride {
        case "legacy": return .legacy
        case "packed": return .packed
        default: return ProfileCompiler.format(forFirmware: firmwareVersion)
        }
    }

    private let ble = WendougeeBLETransport()
    private var userInitiatedDisconnect = false
    private var lastPeripheralID: UUID?
    private var modbusStream = ModbusStreamReassembler()
    private var controlStream = ControlFrameStream()
    private var pollTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var pollCounter = 0

    private struct PendingCommand {
        let id: UUID
        let request: Data
        let expectedFC: UInt8
        let timeout: TimeInterval
        var retriesLeft: Int
        let label: String
        let continuation: CheckedContinuation<Data, Error>
    }
    private var commandQueue: [PendingCommand] = []
    private var activeCommand: PendingCommand?
    private var activeTimeoutTask: Task<Void, Never>?

    // Mock 仿真内部状态
    private var mockLoopTask: Task<Void, Never>?
    private var mockBrewStart: Date?
    private var mockActiveProfile: BrewProfile = BrewProfile.presets[0]
    private var mockFinishOverride: (kind: FinishKind, value: Double)?
    private var mockScaleWeightG = 0.0
    private var mockScaleBaselineAtBrew = 0.0
    private var mockPressure = 0.0
    private var mockFlow = 0.0
    private var mockBrewTemp = 92.0
    private var mockSteamTemp = 124.0
    private var mockVolume = 0.0
    private var mockLastWeightRate = 0.0
    private var mockErrorCode = 0

    init() {
        wireTransport()
        startMockTimer()
    }

    var isBrewingLikeState: Bool {
        switch runStatus {
        case .profile, .manual, .freeVariable: return true
        default: return telemetry.pressureBar > 1.0
        }
    }

    var telemetryAgeSeconds: TimeInterval { Date().timeIntervalSince(telemetry.receivedAt) }

    private func wireTransport() {
        ble.onCentralState = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                self.centralStateText = self.ble.stateDescription
                self.isScanning = self.ble.isScanning
                if state != .poweredOn { self.stopScan() }
            }
        }
        ble.onDiscovered = { [weak self] d in
            Task { @MainActor in
                guard let self else { return }
                if let idx = self.discovered.firstIndex(where: { $0.id == d.id }) {
                    self.discovered[idx] = d
                } else {
                    self.discovered.insert(d, at: 0)
                }
                self.discovered.sort { ($0.isLikelyData ? 0 : 1, $0.rssi) < ($1.isLikelyData ? 0 : 1, $1.rssi) }
            }
        }
        ble.onConnected = { [weak self] id, name in
            Task { @MainActor in
                guard let self else { return }
                self.isConnected = true
                self.isReady = false
                self.peripheralUUID = id
                self.lastPeripheralID = id
                self.connectedDeviceName = name
                self.lastUploadVerified = false
                self.errorBanner = nil
                self.onLastPeripheral?(id)
                self.log("GATT 已连接 \(name)，发现特征…")
            }
        }
        ble.onDisconnected = { [weak self] id, error in
            Task { @MainActor in
                guard let self else { return }
                let wasConnected = self.isConnected
                self.failAllCommands(ModbusProtocolError.deviceNotReady("蓝牙连接已断开"))
                self.pollTask?.cancel()
                self.isConnected = false
                self.isReady = false
                self.runStatus = .unknown
                if !self.isMockMode { self.connectedDeviceName = "未连接咖啡机" }
                self.log("蓝牙断开 \(id.uuidString.prefix(8)) \(error?.localizedDescription ?? "")")
                if !self.isMockMode && wasConnected && !self.userInitiatedDisconnect && self.autoReconnect {
                    self.scheduleReconnect(id: id)
                }
            }
        }
        ble.onReady = { [weak self] id in
            Task { @MainActor in await self?.initializeAfterGATTReady() }
        }
        ble.onModbusData = { [weak self] data in
            Task { @MainActor in self?.handleModbusData(data) }
        }
        ble.onControlData = { [weak self] data in
            Task { @MainActor in self?.handleControlData(data) }
        }
        ble.onError = { [weak self] msg in
            Task { @MainActor in
                guard let self else { return }
                self.log("BLE: \(msg)")
                if !self.isReady { self.errorBanner = msg }
            }
        }
    }

    func log(_ message: String) {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss.SSS"
        logs.insert("\(fmt.string(from: Date())) \(message)", at: 0)
        if logs.count > 300 { logs.removeLast(logs.count - 300) }
    }

    func exportDiagnostics() throws -> URL {
        let body = ([
            "OpenDATA diagnostic \(ISO8601DateFormatter().string(from: Date()))",
            "mock=\(isMockMode) connected=\(isConnected) ready=\(isReady) status=\(runStatus.rawValue)",
            "firmware=\(String(describing: firmwareVersion)) format=\(effectiveFormat.rawValue) weightSource=\(weightSource.rawValue)",
            "config=\(config)", "telemetry=\(telemetry)",
            "--- recent events ---"
        ] + Array(logs.reversed())).joined(separator: "\n")
        return try LocalStore.writeTemp(Data(body.utf8), filename: "OpenDATA-诊断-\(Int(Date().timeIntervalSince1970)).txt")
    }

    // MARK: - 连接与扫描

    func startScan(expanded: Bool = false) {
        userInitiatedDisconnect = false
        reconnectTask?.cancel()
        if isMockMode {
            startMockSimulation()
            return
        }
        discovered.removeAll()
        if expanded { ble.startExpandedScan() } else { ble.startScan() }
        isScanning = true
        log(expanded ? "开始扩展蓝牙扫描" : "开始扫描 DATA-S（按服务 UUID）")
    }

    func stopScan() {
        ble.stopScan()
        isScanning = false
    }

    func connect(peripheralID: UUID) {
        userInitiatedDisconnect = false
        reconnectTask?.cancel()
        if isMockMode { setMockMode(false) }
        lastPeripheralID = peripheralID
        onLastPeripheral?(peripheralID)
        isConnected = false
        isReady = false
        errorBanner = nil
        log("正在连接 \(peripheralID.uuidString.prefix(8))…")
        ble.connect(id: peripheralID)
    }

    func reconnectLast(savedIDString: String) {
        guard !isMockMode else { startMockSimulation(); return }
        let candidate = lastPeripheralID?.uuidString ?? savedIDString
        if let id = UUID(uuidString: candidate) {
            connect(peripheralID: id)
        } else {
            startScan()
        }
    }

    func disconnect() {
        userInitiatedDisconnect = true
        reconnectTask?.cancel()
        pollTask?.cancel()
        failAllCommands(ModbusProtocolError.cancelled("用户断开连接"))
        ble.disconnect()
        isConnected = false
        isReady = false
        runStatus = .unknown
        if !isMockMode { connectedDeviceName = "未连接咖啡机" }
    }

    private func scheduleReconnect(id: UUID) {
        reconnectTask?.cancel()
        reconnectTask = Task { [weak self] in
            for attempt in 1...6 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, !Task.isCancelled, !self.userInitiatedDisconnect, !self.isConnected, !self.isMockMode else { return }
                self.log("自动重连第 \(attempt) 次")
                self.ble.connect(id: id)
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if self.isConnected && self.isReady { return }
            }
        }
    }

    private func initializeAfterGATTReady() async {
        modbusStream.reset()
        controlStream.reset()
        ble.writeControl(FF55Codec.setLanguage)
        try? await Task.sleep(nanoseconds: 350_000_000)
        do {
            _ = try await refreshConfig()
            if let w = try? await readSingleRegister(WDG.waterAlarmRegister) { config.waterAlarmEnabled = (w == 1) }
            firmwareVersion = try? await readSingleRegister(WDG.firmwareRegister, timeout: 1.0)
            try await readTelemetryNow()
            try await refreshStatusNow()
            isReady = true
            isConnected = true
            errorBanner = nil
            log("初始化完成：固件 \(firmwareVersion.map(String.init) ?? "未知")，曲线格式 \(effectiveFormat.label)")
            startPollingLoop()
            // 后台轻量探测机身附件，不打断正常轮询。
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 500_000_000)
                try? await self?.sendControlFrame(FF55Codec.scaleSearchQuery)
            }
        } catch {
            errorBanner = "初始化通讯未完成：\(error.localizedDescription)。可点【重试初始化】或检查是否被官方 App 同时占用。"
            log(errorBanner ?? "")
        }
    }

    func retryInitialization() async {
        guard isConnected, !isMockMode else { return }
        isReady = false
        await initializeAfterGATTReady()
    }

    // MARK: - Modbus 队列（严格串行；动作脉冲绝不重试）

    private func runModbus(_ request: Data, expectedFC: UInt8, timeout: TimeInterval = 0.8,
                           allowRetry: Bool = true, label: String) async throws -> Data {
        guard !isMockMode, isConnected else {
            if isMockMode { throw ModbusProtocolError.deviceNotReady("演示模式不走真实 Modbus") }
            throw ModbusProtocolError.deviceNotReady("机器未连接")
        }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            commandQueue.append(PendingCommand(id: UUID(), request: request, expectedFC: expectedFC,
                                               timeout: timeout, retriesLeft: allowRetry ? 2 : 0,
                                               label: label, continuation: cont))
            pumpQueue()
        }
    }

    private func pumpQueue() {
        guard activeCommand == nil else { return }
        guard isConnected, !isMockMode else {
            failAllCommands(ModbusProtocolError.deviceNotReady("连接不可用"))
            return
        }
        guard !commandQueue.isEmpty else { return }
        let next = commandQueue.removeFirst()
        activeCommand = next
        ble.writeModbus(next.request)
        armActiveTimeout()
    }

    private func armActiveTimeout() {
        activeTimeoutTask?.cancel()
        guard let item = activeCommand else { return }
        let id = item.id
        let nanos = UInt64(item.timeout * 1_000_000_000)
        activeTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            self?.handleActiveTimeout(id: id)
        }
    }

    private func handleActiveTimeout(id: UUID) {
        guard var item = activeCommand, item.id == id else { return }
        if item.retriesLeft > 0 {
            item.retriesLeft -= 1
            activeCommand = item
            log("Modbus 超时重试（\(item.label)）")
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard let self, self.activeCommand?.id == id else { return }
                self.ble.writeModbus(item.request)
                self.armActiveTimeout()
            }
        } else {
            completeActive(.failure(ModbusProtocolError.timeout(item.label)))
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 160_000_000)
                self?.pumpQueue()
            }
        }
    }

    private func completeActive(_ result: Result<Data, Error>) {
        guard let item = activeCommand else { return }
        activeTimeoutTask?.cancel()
        activeCommand = nil
        switch result {
        case .success(let data): item.continuation.resume(returning: data)
        case .failure(let error): item.continuation.resume(throwing: error)
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000)
            self?.pumpQueue()
        }
    }

    private func failAllCommands(_ error: Error) {
        activeTimeoutTask?.cancel()
        if let active = activeCommand {
            activeCommand = nil
            active.continuation.resume(throwing: error)
        }
        let queued = commandQueue
        commandQueue.removeAll()
        for item in queued { item.continuation.resume(throwing: error) }
    }

    private func handleModbusData(_ data: Data) {
        let frames = modbusStream.push(data)
        for frame in frames {
            if let active = activeCommand,
               ModbusCodec.matchesResponse(frame, request: active.request, expectedFC: active.expectedFC) {
                completeActive(.success(frame))
            }
        }
    }

    private func readSingleRegister(_ address: Int, timeout: TimeInterval = 0.8) async throws -> Int {
        let req = try ModbusCodec.readHolding(address: address, count: 1)
        let resp = try await runModbus(req, expectedFC: 0x03, timeout: timeout, allowRetry: true, label: "读寄存器 \(address)")
        return try ModbusCodec.parseRegisters(resp, expectedCount: 1)[0]
    }

    private func writeSingle(_ address: Int, value: Int) async throws {
        let req = try ModbusCodec.writeRegister(address: address, value: value)
        _ = try await runModbus(req, expectedFC: 0x06, timeout: 0.8, allowRetry: true, label: "写寄存器 \(address)=\(value)")
    }

    private func writeBlock(_ address: Int, values: [Int]) async throws {
        let req = try ModbusCodec.writeRegisters(address: address, values: values)
        _ = try await runModbus(req, expectedFC: 0x10, timeout: 0.85, allowRetry: true, label: "写寄存器块 \(address) (\(values.count)字)")
    }

    @discardableResult
    private func pulseCoil(_ coil: Int) async throws -> Bool {
        // 参考 GeeFlow ModbusSession.pulseCoil（DATA-S 实测）：ON 绝不重试，但即使按下超时/抛错也必须尝试 OFF 释放。
        let onReq = try ModbusCodec.writeCoil(address: coil, on: true)
        let offReq = try ModbusCodec.writeCoil(address: coil, on: false)
        func release() async throws {
            _ = try await runModbus(offReq, expectedFC: 0x05, timeout: 4.0, allowRetry: true, label: "释放线圈 \(coil) OFF")
        }
        do {
            _ = try await runModbus(onReq, expectedFC: 0x05, timeout: 1.0, allowRetry: false, label: "点动线圈 \(coil) ON")
            try? await Task.sleep(nanoseconds: 100_000_000)
        } catch {
            let pressError = error
            _ = try? await Task { @MainActor in try? await release() }.value
            throw pressError
        }
        try await release()
        return true
    }

    // MARK: - 遥测、状态与轮询

    @discardableResult
    func readTelemetryNow() async throws -> MachineTelemetry {
        let req = try ModbusCodec.readHolding(address: WDG.telemetryBase, count: WDG.telemetryCount)
        let resp = try await runModbus(req, expectedFC: 0x03, timeout: 0.65, allowRetry: false, label: "遥测 1404")
        let t = try ModbusCodec.parseTelemetry(resp, weightSource: weightSource)
        telemetry = t
        lastPollAt = Date()
        return t
    }

    @discardableResult
    func refreshStatusNow() async throws -> MachineRunStatus {
        let req = try ModbusCodec.readCoils(address: WDG.statusCoilBase, count: WDG.statusCoilCount)
        let resp = try await runModbus(req, expectedFC: 0x01, timeout: 0.65, allowRetry: false, label: "状态线圈 182")
        let s = try ModbusCodec.parseRunStatus(resp)
        runStatus = s
        return s
    }

    @discardableResult
    func refreshConfig() async throws -> MachineConfig {
        let req = try ModbusCodec.readHolding(address: WDG.configBase, count: WDG.configCount)
        let resp = try await runModbus(req, expectedFC: 0x03, timeout: 0.9, allowRetry: true, label: "参数区 0")
        var water: Bool? = nil
        if let w = try? await readSingleRegister(WDG.waterAlarmRegister, timeout: 0.5) { water = (w == 1) }
        let c = try ModbusCodec.parseConfig(resp, waterAlarmEnabled: water)
        config = c
        return c
    }

    private func startPollingLoop() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                if self.isMockMode {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    continue
                }
                guard self.isConnected && self.isReady else {
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    continue
                }
                let idleQueue = self.activeCommand == nil && self.commandQueue.isEmpty
                if idleQueue {
                    _ = try? await self.readTelemetryNow()
                    _ = try? await self.refreshStatusNow()
                } else {
                    try? await Task.sleep(nanoseconds: 60_000_000)
                }
                self.pollCounter += 1
                if self.pollCounter % 20 == 0, (try? await self.refreshConfig()) != nil { }
                let busy = self.runStatus != .idle && self.runStatus != .unknown
                try? await Task.sleep(nanoseconds: UInt64((busy ? 0.11 : 0.21) * 1_000_000_000))
            }
        }
    }

    // MARK: - 参数与手动控制

    func setBrewTemperature(_ tempC: Int) async throws {
        guard (85...100).contains(tempC) else { throw ModbusProtocolError.invalidArgument("冲泡水温范围 85–100°C") }
        if isMockMode {
            config.brewTempTarget = tempC
            log("演示：冲泡目标温度设为 \(tempC)°C")
            return
        }
        try await writeSingle(WDG.regBrewTemp, value: tempC)
        config.brewTempTarget = tempC
        log("写入冲泡目标温度 \(tempC)°C")
    }

    func setSteamTemperature(_ tempC: Int) async throws {
        guard (105...135).contains(tempC) else { throw ModbusProtocolError.invalidArgument("蒸汽温度范围 105–135°C") }
        if isMockMode { config.steamTempTarget = tempC; return }
        try await writeSingle(WDG.regSteamTemp, value: tempC)
        config.steamTempTarget = tempC
        log("写入蒸汽目标温度 \(tempC)°C")
    }

    func setBoiler(brewEnabled: Bool? = nil, steamEnabled: Bool? = nil) async throws {
        if let brewEnabled {
            if isMockMode { config.brewBoilerEnabled = brewEnabled }
            else {
                try await writeSingle(WDG.regBrewBoilerState, value: brewEnabled ? 0 : 1)
                config.brewBoilerEnabled = brewEnabled
            }
        }
        if let steamEnabled {
            if isMockMode { config.steamBoilerEnabled = steamEnabled }
            else {
                try await writeSingle(WDG.regSteamBoilerState, value: steamEnabled ? 0 : 1)
                config.steamBoilerEnabled = steamEnabled
            }
        }
    }

    func setHeatingFullSpeed(_ enabled: Bool) async throws {
        if isMockMode { config.heatingModeFullSpeed = enabled; return }
        try await writeSingle(WDG.regHeatingMode, value: enabled ? 1 : 0)
        config.heatingModeFullSpeed = enabled
    }

    func setWaterAlarmEnabled(_ enabled: Bool) async throws {
        if isMockMode { config.waterAlarmEnabled = enabled; return }
        try await writeSingle(WDG.waterAlarmRegister, value: enabled ? 1 : 0)
        config.waterAlarmEnabled = enabled
    }

    func startManualBrew(timeS: Double, pressureBar: Double) async throws {
        guard timeS >= 1, timeS <= 120, pressureBar >= 0.5, pressureBar <= 12 else {
            throw ModbusProtocolError.invalidArgument("手动萃取需 1–120s、0.5–12 bar")
        }
        if isMockMode {
            try await ensureIdleForAction()
            var p = BrewProfile(name: "手动定压", brewTempC: config.brewTempTarget, finishKind: .volume,
                                finishValue: 200, stages: [BrewStage(label: "手动", duration: Int(timeS.rounded()), priority: .pressure, pressure: pressureBar)])
            mockStartBrew(with: p, finishOverride: (.volume, max(80, pressureBar * 2 * timeS)))
            runStatus = .manual
            return
        }
        _ = try await refreshStatusNow()
        guard runStatus == .idle else { throw ModbusProtocolError.deviceNotReady("机器当前为 \(runStatus.label)，不能启动手动萃取") }
        try await writeSingle(WDG.regManualBrewTime, value: Int((timeS * 10).rounded()))
        try await writeSingle(WDG.regManualBrewPressure, value: Int((pressureBar * 10).rounded()))
        try await pulseCoil(WDG.coilManualToggle)
        config.manualBrewTimeS = timeS
        config.manualBrewPressureBar = pressureBar
        log("手动萃取启动：\(String(format: "%.1f", timeS))s / \(String(format: "%.1f", pressureBar)) bar")
    }

    func startCleaning() async throws {
        if isMockMode { runStatus = runStatus == .cleaning ? .idle : .cleaning; log("演示：冲洗/清洁状态切换"); return }
        try await ensureIdleForAction()
        try await pulseCoil(WDG.coilCleaningToggle)
        log("已发送冲洗/清洁点动脉冲")
    }

    func startFreeVariable(mode: StagePriority, target: Double) async throws {
        guard target >= 0 else { throw ModbusProtocolError.invalidArgument("自由曲线目标不能为负") }
        if mode == .pressure && target > 12 { throw ModbusProtocolError.invalidArgument("压力最大 12 bar") }
        if mode == .flow && target > 10 { throw ModbusProtocolError.invalidArgument("自由变流 App 上限 10 ml/s") }
        if isMockMode {
            try await ensureIdleForAction()
            let stage = BrewStage(label: "自由变", duration: 120, priority: mode, pressure: mode == .pressure ? target : 0, flow: mode == .flow ? target : 0)
            let p = BrewProfile(name: "自由\(mode.label)", brewTempC: config.brewTempTarget, finishKind: .volume, finishValue: 180, stages: [stage])
            mockStartBrew(with: p, finishOverride: (.volume, 200))
            runStatus = .freeVariable
            return
        }
        _ = try await refreshStatusNow()
        guard runStatus == .idle else { throw ModbusProtocolError.deviceNotReady("机器非待机，无法进入自由变压/变流") }
        try await writeSingle(WDG.regFreeVarPrepare, value: WDG.freeVarPrepareValue)
        try await writeSingle(WDG.regFreeVarMode, value: mode == .pressure ? 0 : 1)
        try await pulseCoil(WDG.coilFreeVarToggle)
        try? await Task.sleep(nanoseconds: 200_000_000)
        try await updateFreeVariableTarget(mode: mode, target: target)
        log("自由\(mode.label)启动，初始目标 \(target)")
    }

    func updateFreeVariableTarget(mode: StagePriority, target: Double) async throws {
        if isMockMode {
            guard mode == .pressure || mode == .flow else { return }
            mockActiveProfile = BrewProfile(name: "自由", brewTempC: config.brewTempTarget, finishKind: .volume, finishValue: 200,
                                            stages: [BrewStage(label: "自由", duration: 120, priority: mode,
                                                               pressure: mode == .pressure ? target : 0, flow: mode == .flow ? target : 0)])
            return
        }
        let values = mode == .pressure ? [Int((target * 10).rounded()), 0] : [0, Int((target * 10).rounded())]
        try await writeBlock(WDG.regFreeVarTargetBase, values: values)
    }

    private func ensureIdleForAction() throws {
        guard runStatus == .idle || runStatus == .unknown else {
            throw ModbusProtocolError.deviceNotReady("机器当前为 \(runStatus.label)，请先停止当前流程")
        }
        if telemetry.isWaterAlarm { throw ModbusProtocolError.deviceNotReady("存在缺水报警，请加好水并复位") }
    }

    func stopBrewing() async throws {
        if isMockMode {
            if mockBrewStart != nil { finishMockBrew() }
            else if runStatus == .cleaning { runStatus = .idle }
            else { runStatus = .idle; mockPressure = 0 }
            log("演示：执行停止萃取")
            return
        }
        let s: MachineRunStatus
        do { s = try await refreshStatusNow() } catch { s = runStatus }
        switch s {
        case .profile:
            try await pulseCoil(WDG.coilProfileToggle)
        case .manual:
            try await pulseCoil(WDG.coilManualToggle)
        case .freeVariable:
            try? await writeBlock(WDG.regFreeVarTargetBase, values: [0, 0])
            if (try? await refreshStatusNow()) == .freeVariable { try await pulseCoil(WDG.coilFreeVarToggle) }
        case .cleaning:
            try await pulseCoil(WDG.coilCleaningToggle)
        case .idle:
            log("停止请求到达时机器已是待机，未发送线圈脉冲（防误触开关）")
        default:
            log("停止请求时状态为 \(s.label)，未盲目点动开关线圈；必要时请按机身按键停机")
        }
    }

    // MARK: - 曲线下发、回读、绑定与启动

    func uploadProfile(_ profile: BrewProfile, isBinding: Bool = false,
                       finishOverride: (kind: FinishKind, value: Double)? = nil) async throws -> Bool {
        let issues = ProfileCompiler.validationErrors(profile, maxPressure: 12, maxFlow: 10)
        guard issues.isEmpty else { throw ModbusProtocolError.invalidArgument(issues.joined(separator: "；")) }

        if isMockMode {
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard runStatus == .idle || runStatus == .unknown else { throw ModbusProtocolError.deviceNotReady("演示机正在运行，不能覆盖曲线") }
            uploadedWorkingProfile = profile
            lastUploadedProfileID = profile.id
            lastUploadVerified = true
            mockFinishOverride = finishOverride
            lastUploadSummary = "演示模式：已写入 \(effectiveFormat.label) 工作区并通过仿真回读"
            log(lastUploadSummary)
            return true
        }

        try await refreshStatusNow()
        guard runStatus == .idle else { throw ModbusProtocolError.deviceNotReady("机器正在 \(runStatus.label)，请先停止再写入曲线") }

        let plan = try ProfileCompiler.buildPlan(profile: profile, isBinding: isBinding,
                                                 format: effectiveFormat, finishOverride: finishOverride)
        lastUploadVerified = false
        lastUploadSummary = "正在写入 \(plan.format.label)…"
        log("下发曲线「\(profile.name)」到基址 \(plan.base)，格式 \(plan.format.rawValue)")

        for w in plan.writes {
            let req = try w.frameData()
            _ = try await runModbus(req, expectedFC: w.usesSingleFunction ? 0x06 : 0x10,
                                    timeout: 0.8, allowRetry: true, label: "写曲线 @\(w.address)")
        }
        lastUploadedProfileID = profile.id
        uploadedWorkingProfile = profile

        var verifiedBlocks = 0
        do {
            for block in plan.readback {
                let req = try ModbusCodec.readHolding(address: block.address, count: block.expected.count)
                let resp = try await runModbus(req, expectedFC: 0x03, timeout: 0.8, allowRetry: true, label: "回读曲线 @\(block.address)")
                let actual = try ModbusCodec.parseRegisters(resp, expectedCount: block.expected.count)
                guard actual == block.expected else {
                    throw ModbusProtocolError.verificationFailed("@\(block.address) 期望 \(block.expected)，实读 \(actual)")
                }
                verifiedBlocks += 1
            }
        } catch {
            lastUploadVerified = false
            lastUploadSummary = "已写入全部块（\(plan.writes.count) 块），回读在第 \(verifiedBlocks + 1) 块中断：\(error.localizedDescription)"
            log(lastUploadSummary)
            throw ModbusProtocolError.verificationFailed("曲线已写入但回读未通过：\(error.localizedDescription)")
        }

        if let bind = plan.bindExtraWrite {
            let req = try bind.frameData()
            _ = try await runModbus(req, expectedFC: 0x10, timeout: 0.8, allowRetry: true, label: "绑定机身一键曲线")
        }

        lastUploadVerified = true
        lastUploadSummary = "下发并逐块回读一致：\(profile.name)（\(plan.format.label)，\(plan.readback.count) 组校验）"
        log(lastUploadSummary)
        return true
    }

    /// 工作槽已上传后的启动点动。只发送一次脉冲，绝不因超时盲目重发开关。
    @discardableResult
    func triggerUploadedProfileStart() async throws -> Bool {
        guard uploadedWorkingProfile != nil else {
            throw ModbusProtocolError.deviceNotReady("尚未下发曲线到工作槽")
        }
        if isMockMode {
            guard let p = uploadedWorkingProfile else { return false }
            try ensureIdleForAction()
            mockStartBrew(with: p, finishOverride: mockFinishOverride)
            return true
        }
        _ = try await refreshStatusNow()
        guard runStatus == .idle else {
            throw ModbusProtocolError.deviceNotReady("启动前状态变为 \(runStatus.label)，已取消本次启动")
        }
        try await pulseCoil(WDG.coilProfileToggle)
        log("已发送曲线启动点动脉冲（150），等待机器进入萃取…")

        for _ in 0..<11 {
            try? await Task.sleep(nanoseconds: 300_000_000)
            if (try? await refreshStatusNow()) == .profile || telemetry.pressureBar > 0.6 {
                log("已确认进入萃取（状态 \(runStatus.label)，压力 \(String(format: "%.1f", telemetry.pressureBar)) bar）")
                return true
            }
        }
        log("启动脉冲已发，但 3.3s 内未读到 Profile 状态位；未重复点动，请观察机器实际状态")
        return false
    }

    func startProfileBrew(_ profile: BrewProfile) async throws {
        _ = try await uploadProfile(profile, isBinding: false)
        let confirmed = try await triggerUploadedProfileStart()
        if !confirmed {
            throw ModbusProtocolError.deviceNotReady("启动脉冲已发送但 3.3 秒内未读到萃取状态；为防止误触开关未重复点动，请确认机身状态（若正在出水请立即按停止）")
        }
    }

    func bindProfileToShortcut(_ profile: BrewProfile) async throws {
        _ = try await uploadProfile(profile, isBinding: true)
        if !isMockMode {
            // 写入后读回绑定寄存器确认
            if let v = try? await readSingleRegister(WDG.bindProfileRegister) {
                guard v == 1 else { throw ModbusProtocolError.verificationFailed("绑定寄存器 \(WDG.bindProfileRegister) 读回 \(v)") }
            }
        }
        log("已写入机身绑定曲线槽并确认绑定寄存器 = 1")
    }

    // MARK: - 机身附件（FF55）

    private func handleControlData(_ data: Data) {
        let frames = controlStream.push(data)
        for f in frames {
            guard let event = FF55Codec.parseEvent(f) else { continue }
            switch event {
            case .integrationFlags(let flags):
                integrationFlags = flags
            case .scanStatus:
                break
            case .scaleFound(let name), .scaleHistory(let name):
                if FF55Codec.isScaleName(name) || !FF55Codec.isGrinderName(name) {
                    if !foundScaleNames.contains(name) { foundScaleNames.append(name) }
                }
            case .scaleConnected(let name):
                if !isGrinderOnly(name) {
                    connectedScaleName = name
                    if !foundScaleNames.contains(name) { foundScaleNames.append(name) }
                }
            case .scaleDisconnected(let name):
                if connectedScaleName == name || connectedScaleName == nil { connectedScaleName = nil }
            case .scaleStatus(let name):
                connectedScaleName = name
                if let name, !foundScaleNames.contains(name) { foundScaleNames.append(name) }
            case .grinderFound(let name):
                if !foundGrinderNames.contains(name) { foundGrinderNames.append(name) }
            case .grinderConnected(let name):
                connectedGrinderName = name
                if !foundGrinderNames.contains(name) { foundGrinderNames.append(name) }
            case .grinderDisconnected(let name):
                if connectedGrinderName == name { connectedGrinderName = nil }
            case .grinderStatus(let name):
                connectedGrinderName = name
            case .grinderGrindStatus(let standing, let status):
                grinderStanding = standing
                grinderOperationStatus = status
            }
        }
    }

    private func isGrinderOnly(_ name: String) -> Bool { FF55Codec.isGrinderName(name) }

    private func sendControlFrame(_ data: Data) async throws {
        if isMockMode { simulateControlFrame(data); return }
        guard isConnected else { throw ModbusProtocolError.deviceNotReady("机器未连接") }
        ble.writeControl(data)
        try? await Task.sleep(nanoseconds: 150_000_000)
    }

    func refreshAccessories() async throws {
        try await sendControlFrame(FF55Codec.scaleSearchQuery)
        if isMockMode {
            integrationFlags |= 0x05
            return
        }
        if integrationFlags & 0x04 != 0 || integrationFlags & 0x01 != 0 {
            try await sendControlFrame(FF55Codec.scaleScan)
            try await sendControlFrame(FF55Codec.scaleStatusRequest)
        }
        log("已查询机身附件集成标志并刷新状态")
    }

    func scanMachineScales() async throws {
        if integrationFlags & 0x04 == 0 {
            try await setScaleBridgeEnabled(true)
            try await Task.sleep(nanoseconds: 600_000_000)
        }
        try await sendControlFrame(FF55Codec.scaleScan)
        try await sendControlFrame(FF55Codec.scaleStatusRequest)
    }

    func scanMachineGrinders() async throws {
        if integrationFlags & 0x01 == 0 {
            try await setGrinderBridgeEnabled(true)
            try await Task.sleep(nanoseconds: 600_000_000)
        }
        try await sendControlFrame(FF55Codec.scaleScan)
        try await sendControlFrame(FF55Codec.scaleStatusRequest)
    }

    func setScaleBridgeEnabled(_ enabled: Bool) async throws {
        if isMockMode {
            integrationFlags = enabled ? (integrationFlags | 0x04) : (integrationFlags & ~0x04)
            return
        }
        let flags = integrationFlags != 0 ? integrationFlags : 5
        try await sendControlFrame(FF55Codec.integrationConnectivity(flags: flags, mask: 0x04, enabled: enabled))
        integrationFlags = enabled ? (integrationFlags | 0x04) : (integrationFlags & ~0x04)
    }

    func setGrinderBridgeEnabled(_ enabled: Bool) async throws {
        if isMockMode {
            integrationFlags = enabled ? (integrationFlags | 0x01) : (integrationFlags & ~0x01)
            return
        }
        let flags = integrationFlags != 0 ? integrationFlags : 4
        try await sendControlFrame(FF55Codec.integrationConnectivity(flags: flags, mask: 0x01, enabled: enabled))
        integrationFlags = enabled ? (integrationFlags | 0x01) : (integrationFlags & ~0x01)
        if enabled {
            try await sendControlFrame(FF55Codec.scaleListRequest)
            try await sendControlFrame(FF55Codec.scaleScan)
        }
    }

    func connectMachineScale(named name: String) async throws {
        if isMockMode {
            if FF55Codec.isGrinderName(name) { connectedGrinderName = name; grinderOperationStatus = 0 }
            else { connectedScaleName = name }
            return
        }
        if FF55Codec.isGrinderName(name), integrationFlags & 0x01 == 0 {
            try await setGrinderBridgeEnabled(true)
            try await Task.sleep(nanoseconds: 400_000_000)
        } else if !FF55Codec.isGrinderName(name), integrationFlags & 0x04 == 0 {
            try await setScaleBridgeEnabled(true)
            try await Task.sleep(nanoseconds: 400_000_000)
        }
        try await sendControlFrame(FF55Codec.connectAccessory(name: name))
        log("已发送机身连接配件请求：\(name)")
    }

    func disconnectMachineScale() async throws {
        if isMockMode { connectedScaleName = nil; return }
        guard let name = connectedScaleName else { return }
        try await sendControlFrame(FF55Codec.disconnectAccessory(name: name))
        connectedScaleName = nil
        log("已请求断开机身电子秤：\(name)")
    }

    func disconnectMachineGrinder() async throws {
        if isMockMode { connectedGrinderName = nil; return }
        guard let name = connectedGrinderName else { return }
        try await sendControlFrame(FF55Codec.disconnectAccessory(name: name))
        connectedGrinderName = nil
        log("已请求断开机身磨豆机：\(name)")
    }

    func runSingleDoseGrinder(size: Int, rpm: Int) async throws {
        guard (0...600).contains(size), (200...1000).contains(rpm) else {
            throw ModbusProtocolError.invalidArgument("研磨度需 0–600，转速需 200–1000 RPM")
        }
        guard connectedGrinderName != nil else { throw ModbusProtocolError.deviceNotReady("未连接兼容蓝牙磨豆机") }
        if isMockMode {
            grinderOperationStatus = 1
            log("演示：磨豆机以 size=\(size), rpm=\(rpm) 研磨 6 秒")
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                self?.grinderOperationStatus = 0
            }
            return
        }
        guard grinderOperationStatus == nil || grinderOperationStatus == 0 else {
            throw ModbusProtocolError.deviceNotReady("磨豆机非空闲状态（当前状态码 \(grinderOperationStatus!)）")
        }
        guard let standing = grinderStanding else {
            throw ModbusProtocolError.deviceNotReady("尚未收到磨豆机 0x20 状态帧（含 standing），请稍候或重新刷新后再试")
        }
        try await sendControlFrame(FF55Codec.grindCommand(standing: standing, size: size, rpm: rpm))
        log("发送磨豆机指令：size=\(size)，rpm=\(rpm)")
    }

    private func simulateControlFrame(_ data: Data) {
        let b = [UInt8](data)
        guard b.count > 7 else { return }
        switch b[4] {
        case 0x80:
            let name = String(decoding: b[7..<(b.count - 1)], as: UTF8.self)
            if FF55Codec.isGrinderName(name) { connectedGrinderName = name } else { connectedScaleName = name }
        case 0x87:
            let name = String(decoding: b[7..<(b.count - 1)], as: UTF8.self)
            if connectedScaleName == name { connectedScaleName = nil }
            if connectedGrinderName == name { connectedGrinderName = nil }
        default: break
        }
    }

    // MARK: - Mock 仿真器

    func setMockMode(_ enabled: Bool) {
        if enabled == isMockMode {
            if enabled { startMockSimulation() }
            return
        }
        if enabled { startMockSimulation() } else { stopMockSimulation() }
        onPreferenceChange?()
    }

    private func startMockSimulation() {
        ble.disconnect()
        isMockMode = true
        isConnected = true
        isReady = true
        peripheralUUID = nil
        connectedDeviceName = "OpenDATA 仿真 DATA-S"
        firmwareVersion = 18713
        runStatus = .idle
        config.brewTempTarget = 92
        config.brewBoilerEnabled = true
        config.steamBoilerEnabled = false
        connectedScaleName = "BOOKOO-MOCK"
        foundScaleNames = ["BOOKOO-MOCK", "TFY_Mock"]
        foundGrinderNames = ["BGM_MockPro"]
        integrationFlags = 0x05
        grinderStanding = 0
        grinderOperationStatus = 0
        errorBanner = nil
        lastUploadVerified = false
        log("进入内置 DATA-S 仿真模式（固件模拟 18713，可手动改格式）")
    }

    private func stopMockSimulation() {
        isMockMode = false
        isConnected = false
        isReady = false
        runStatus = .unknown
        connectedScaleName = nil
        connectedDeviceName = "未连接咖啡机"
        telemetry = MachineTelemetry()
        mockBrewStart = nil
        onPreferenceChange?()
        startScan()
    }

    private func startMockTimer() {
        mockLoopTask?.cancel()
        mockLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 120_000_000)
                self?.stepMock(dt: 0.12)
            }
        }
    }

    private func mockStartBrew(with profile: BrewProfile, finishOverride: (kind: FinishKind, value: Double)?) {
        mockActiveProfile = profile
        mockFinishOverride = finishOverride
        mockBrewStart = Date()
        mockPressure = 0
        mockFlow = 0
        mockVolume = 0
        mockScaleBaselineAtBrew = mockScaleWeightG
        mockLastWeightRate = 0
        runStatus = .profile
        lastUploadVerified = lastUploadVerified
    }

    private func finishMockBrew() {
        mockBrewStart = nil
        runStatus = .idle
        let netW = mockScaleWeightG - mockScaleBaselineAtBrew
        log("萃取结束：净液重 \(String(format: "%.1f", netW))g，泵水 \(String(format: "%.0f", mockVolume))mL")
    }

    private func stepMock(dt: Double) {
        guard isMockMode else { return }
        let targetBrew = Double(config.brewTempTarget)
        mockBrewTemp += (targetBrew - mockBrewTemp) * min(1, dt * 0.35)
        let targetSteam = config.steamBoilerEnabled ? Double(config.steamTempTarget) : min(108, mockSteamTemp)
        mockSteamTemp += (targetSteam - mockSteamTemp) * min(1, dt * 0.05)

        var elapsed = 0.0
        if let start = mockBrewStart {
            elapsed = Date().timeIntervalSince(start)
            let pt = mockActiveProfile.targetPoint(at: elapsed)
            let resistance = 2.75 + sin(elapsed * 0.35) * 0.22 // 模拟粉饼阻力
            if pt.active {
                if mockActiveProfile.stages.contains(where: { $0.priority == .flow && $0.flow > 0 }) && pt.pressure == 0 {
                    // 流量优先段
                    mockFlow += (pt.flow - mockFlow) * min(1, dt * 5)
                    let targetP = mockFlow * resistance
                    mockPressure += (targetP - mockPressure) * min(1, dt * 4)
                } else {
                    mockPressure += (pt.pressure - mockPressure) * min(1, dt * 4.5)
                    let targetF = max(0, (mockPressure - 0.3) / resistance)
                    mockFlow += (targetF - mockFlow) * min(1, dt * 5)
                }
            } else {
                mockPressure *= 0.82
                mockFlow *= 0.8
            }
            mockFlow = max(0, mockFlow)
            mockPressure = max(0, mockPressure)
            let prevVol = mockVolume
            mockVolume += mockFlow * dt
            if elapsed > 5.2 || mockVolume > 12 {
                let prevW = mockScaleWeightG
                let desiredFlow = max(0, mockFlow - (mockVolume - prevVol) * 0)
                mockScaleWeightG += max(0, desiredFlow * 0.93 * dt * (elapsed > 6.5 ? 1 : (elapsed - 5.2) / 1.3))
                mockLastWeightRate = max(0, (mockScaleWeightG - prevW) / dt)
            }

            let finish = mockFinishOverride ?? (mockActiveProfile.finishKind, mockActiveProfile.finishValue)
            let nativeScaleReady = connectedScaleName != nil
            if finish.kind == .weight && nativeScaleReady && (mockScaleWeightG - mockScaleBaselineAtBrew) >= finish.value {
                finishMockBrew()
            } else if finish.kind == .volume && mockVolume >= finish.value {
                finishMockBrew()
            } else if elapsed > max(95, mockActiveProfile.plannedWallDuration + 35) {
                finishMockBrew()
            }
        } else {
            mockPressure *= 0.65
            mockFlow *= 0.65
            if runStatus == .cleaning {
                mockFlow = 3.0
                mockVolume += mockFlow * dt
            }
            mockLastWeightRate = 0
        }

        var w = Array(repeating: 0, count: 22)
        w[1] = Int((elapsed * 10).rounded())
        w[2] = mockErrorCode
        w[4] = Int((mockSteamTemp * 10).rounded())
        w[5] = Int((mockBrewTemp * 10).rounded())
        w[6] = Int((mockPressure * 10).rounded())
        w[7] = Int(mockVolume.rounded())
        w[8] = connectedScaleName != nil ? Int((mockScaleWeightG * 10).rounded()) : 0
        w[11] = connectedScaleName != nil ? Int((mockScaleWeightG * 10).rounded()) : 0
        w[13] = Int(elapsed.rounded())
        w[18] = Int(mockFlow.rounded())
        w[19] = Int((mockLastWeightRate * 10).rounded())

        var t = MachineTelemetry()
        t.rawWords = w
        t.steamTempC = Double(w[4]) / 10
        t.brewTempC = Double(w[5]) / 10
        t.pressureBar = Double(w[6]) / 10
        t.volumeMl = Double(w[7])
        t.weight1415G = Double(w[11]) / 10
        t.weight1412G = Double(w[8]) / 10
        t.weightG = connectedScaleName != nil ? t.weight1415G : 0
        t.flowMlS = Double(w[18])
        t.weightRateG = Double(w[19]) / 10
        t.elapsedSeconds = Double(w[1]) / 10
        t.shotTimeS = w[13]
        t.errorCode = mockErrorCode
        t.receivedAt = Date()
        telemetry = t
        lastPollAt = Date()
    }
}
