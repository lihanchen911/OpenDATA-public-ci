import OpenDATACore
import Foundation
import CoreBluetooth

struct DirectScaleCandidate: Identifiable, Equatable {
    let id: UUID
    var name: String
    var kind: DirectScaleKind
    var rssi: Int
}

private final class ScaleBLETransport: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var onState: ((Bool) -> Void)?
    var onDiscover: ((DirectScaleCandidate) -> Void)?
    var onConnected: (() -> Void)?
    var onDisconnected: ((String?) -> Void)?
    var onReady: ((DirectScaleKind) -> Void)?
    var onValue: ((Data) -> Void)?
    var onError: ((String) -> Void)?

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var active: CBPeripheral?
    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var pendingWrites: [Data] = []
    private var writeInFlight = false
    private var kind: DirectScaleKind = .bookoo
    private var pendingServices = 0
    private var notifyEnabled = false
    private var readyEmitted = false
    private var manualDisconnect = false
    private var connectInProgress = false
    private var diagnosticUUIDs: [String] = []

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: DispatchQueue.main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: true])
    }

    var isScanning: Bool { central.isScanning }

    func scan() {
        guard central.state == .poweredOn else { onError?("请先开启手机蓝牙并授权蓝牙权限"); return }
        central.scanForPeripherals(withServices: nil, options: nil)
    }

    func stopScan() {
        if central.isScanning { central.stopScan() }
    }

    private func resetSessionState() {
        writeChar = nil
        notifyChar = nil
        pendingWrites.removeAll()
        writeInFlight = false
        pendingServices = 0
        notifyEnabled = false
        readyEmitted = false
        connectInProgress = false
        diagnosticUUIDs.removeAll(keepingCapacity: true)
    }

    func connect(candidate: DirectScaleCandidate) {
        guard central.state == .poweredOn else { onError?("蓝牙未开启或权限受限"); return }
        guard let p = peripherals[candidate.id] ?? central.retrievePeripherals(withIdentifiers: [candidate.id]).first else {
            onError?("找不到该电子秤，请点右上角「扫描」后重试")
            return
        }
        manualDisconnect = false
        stopScan()
        if let old = active {
            old.delegate = nil
            central.cancelPeripheralConnection(old)
        }
        resetSessionState()
        kind = candidate.kind
        connectInProgress = true
        active = p
        p.delegate = self
        central.connect(p, options: nil)
    }

    func disconnect() {
        manualDisconnect = true
        stopScan()
        if let p = active {
            p.delegate = nil
            central.cancelPeripheralConnection(p)
        }
        active = nil
        resetSessionState()
        onDisconnected?(nil)
    }

    private func failSession(_ reason: String) {
        guard connectInProgress || active != nil else { return }
        manualDisconnect = true
        if let p = active {
            p.delegate = nil
            central.cancelPeripheralConnection(p)
        }
        active = nil
        resetSessionState()
        onDisconnected?(reason)
    }

    func write(_ data: Data) {
        guard connectInProgress || readyEmitted, active != nil, writeChar != nil else { return }
        if pendingWrites.count < 48 {
            pendingWrites.append(data)
        }
        drain()
    }

    private func drain() {
        guard let p = active, let c = writeChar, !pendingWrites.isEmpty else { return }
        // 与 OpenHOYI DeviceSession 一致：优先 withResponse（特征声明支持 .write 时），否则 withoutResponse
        if c.properties.contains(.write) {
            guard !writeInFlight else { return }
            let next = pendingWrites.removeFirst()
            writeInFlight = true
            p.writeValue(next, for: c, type: .withResponse)
        } else {
            while !pendingWrites.isEmpty && p.canSendWriteWithoutResponse {
                let next = pendingWrites.removeFirst()
                p.writeValue(next, for: c, type: .withoutResponse)
            }
        }
    }

    private func targetNotifyCBUUID() -> CBUUID {
        CBUUID(string: kind == .bookoo ? BookooCodec.notifyUUID : TimemoreCodec.notifyUUID)
    }

    private func targetWriteCBUUID() -> CBUUID {
        CBUUID(string: kind == .bookoo ? BookooCodec.writeUUID : TimemoreCodec.writeUUID)
    }

    private func matchesUUID(_ u: CBUUID, expectedUUIDString: String, expectedCB: CBUUID) -> Bool {
        u.isEqual(expectedCB) || canonicalBLEUUID(u.uuidString) == expectedUUIDString.lowercased()
    }

    private func shortID(_ u: CBUUID) -> String {
        let full = canonicalBLEUUID(u.uuidString)
        if full.hasSuffix("-0000-1000-8000-00805f9b34fb"), full.hasPrefix("0000") {
            return String(full.prefix(8)).suffix(4).uppercased()
        }
        return String(u.uuidString.prefix(8))
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onState?(central.state == .poweredOn)
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = (localName?.isEmpty == false ? localName! : (peripheral.name ?? ""))
        let uuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map { $0.uuidString } ?? []
        let mfg = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        guard let k = DirectScaleClassifier.classify(name: name, serviceUUIDs: uuids, manufacturerData: mfg) else { return }
        peripherals[peripheral.identifier] = peripheral
        let displayName = name.isEmpty ? "BOOKOO/电子秤" : name
        onDiscover?(DirectScaleCandidate(id: peripheral.identifier, name: displayName, kind: k, rssi: RSSI.intValue))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard active?.identifier == peripheral.identifier else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.delegate = self
        onConnected?()
        // 发现全部 GATT 服务与特征：BOOKOO_SC 等固件可能把 FF11/FF12 挂在非 0x0FFE 的服务 UUID 下
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard active?.identifier == peripheral.identifier || manualDisconnect else { return }
        active = nil
        resetSessionState()
        onDisconnected?(error?.localizedDescription ?? "系统无法建立 BLE 连接")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard active?.identifier == peripheral.identifier else { return }
        let wasManual = manualDisconnect
        active = nil
        resetSessionState()
        if wasManual {
            onDisconnected?(nil)
        } else {
            let msg = error?.localizedDescription ?? "连接意外断开（秤可能已被其他手机或官方 App 占用）"
            onDisconnected?(msg)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral == active else { return }
        if let error { failSession("发现 GATT 服务失败：\(error.localizedDescription)"); return }
        let services = peripheral.services ?? []
        guard !services.isEmpty else { failSession("未发现电子秤 GATT 服务，请重连"); return }
        pendingServices = services.count
        for s in services {
            peripheral.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral == active else { return }
        pendingServices = max(0, pendingServices - 1)
        for c in service.characteristics ?? [] {
            var tags: [String] = []
            if c.properties.contains(.notify) { tags.append("N") }
            if c.properties.contains(.indicate) { tags.append("I") }
            if c.properties.contains(.write) { tags.append("W") }
            if c.properties.contains(.writeWithoutResponse) { tags.append("WR") }
            diagnosticUUIDs.append("\(shortID(c.uuid))(\(tags.joined(separator: ",")))")
        }
        if pendingServices == 0 {
            finishDiscovery(peripheral)
        }
    }

    private func finishDiscovery(_ peripheral: CBPeripheral) {
        guard peripheral == active else { return }
        let nCB = targetNotifyCBUUID()
        let wCB = targetWriteCBUUID()
        let nStr = kind == .bookoo ? BookooCodec.notifyUUID : TimemoreCodec.notifyUUID
        let wStr = kind == .bookoo ? BookooCodec.writeUUID : TimemoreCodec.writeUUID
        var foundW: CBCharacteristic?
        var foundN: CBCharacteristic?
        for s in peripheral.services ?? [] {
            for c in s.characteristics ?? [] {
                if matchesUUID(c.uuid, expectedUUIDString: wStr, expectedCB: wCB) { foundW = c }
                if matchesUUID(c.uuid, expectedUUIDString: nStr, expectedCB: nCB) { foundN = c }
            }
        }
        guard let wc = foundW, let nc = foundN else {
            let hint = kind == .bookoo ? "BOOKOO 需 FF11/FF12" : "需 FFF1/FFF2"
            let seen = diagnosticUUIDs.prefix(14).joined(separator: " ")
            failSession("未找到 \(hint)（已发现：\(seen)）")
            return
        }
        guard wc.properties.contains(.write) || wc.properties.contains(.writeWithoutResponse) else {
            failSession("写入特征 \(shortID(wc.uuid)) 不支持写操作")
            return
        }
        writeChar = wc
        notifyChar = nc
        // 部分特征只支持 indicate
        peripheral.setNotifyValue(true, for: nc)
        // 兜底：3.5 秒内若 didUpdateNotificationStateFor 未回调但已处于订阅态，自动完成 ready
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard let self else { return }
            if self.notifyChar === nc && nc.isNotifying && !self.readyEmitted {
                self.notifyEnabled = true
                self.completeReady()
            }
        }
    }

    private func completeReady() {
        guard !readyEmitted, writeChar != nil, notifyEnabled else { return }
        readyEmitted = true
        connectInProgress = false
        onReady?(kind)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == active, let nc = notifyChar, characteristic.isEqual(nc) else { return }
        if let error {
            failSession("订阅失败：\(error.localizedDescription)（若系统弹出蓝牙配对请求请点允许；若秤被官方 App 占用请先断开官方 App）")
            return
        }
        notifyEnabled = characteristic.isNotifying
        if notifyEnabled {
            completeReady()
        } else if readyEmitted {
            failSession("电子秤通知已关闭，连接已失效")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == active, error == nil else { return }
        guard let nc = notifyChar, characteristic.uuid.isEqual(nc.uuid) else { return }
        if let data = characteristic.value, !data.isEmpty {
            onValue?(data)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == active else { return }
        writeInFlight = false
        if let error {
            onError?("写入失败：\(error.localizedDescription)")
        }
        drain()
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        drain()
    }
}

@MainActor
final class DirectScaleManager: ObservableObject {
    @Published var candidates: [DirectScaleCandidate] = []
    @Published var isScanning = false
    @Published var isConnected = false
    @Published var connectedName = ""
    @Published var kind: DirectScaleKind = .timemoreESP
    @Published var weightG: Double = 0
    @Published var flowMlS: Double = 0
    @Published var batteryPercent: Int?
    @Published var lastSampleAt: Date?
    @Published var statusText = "未连接直连电子秤"
    @Published var lastTareVerified = false
    @Published var isDemoScale = false
    @Published var connectingCandidateID: UUID?

    private let transport = ScaleBLETransport()
    private var timemoreStream = TimemoreStream()
    private var lastTareAckSuccess = false
    private var tareCounter = 0
    private var demoCupWeightG = 0.0
    private var demoKind: DirectScaleKind = .bookoo
    private var connectAttempt = 0
    var machineWeightProvider: (() -> (weight: Double, flow: Double))? = nil

    init() {
        transport.onDiscover = { [weak self] c in
            Task { @MainActor in
                guard let self else { return }
                if let i = self.candidates.firstIndex(where: { $0.id == c.id }) { self.candidates[i] = c }
                else { self.candidates.insert(c, at: 0) }
            }
        }
        transport.onState = { [weak self] ok in
            Task { @MainActor in self?.isScanning = ok && (self?.transport.isScanning ?? false) }
        }
        transport.onConnected = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.isScanning = false
                self.statusText = "GATT 已连接，正在发现特征并订阅（若弹出系统配对框请点允许）…"
            }
        }
        transport.onDisconnected = { [weak self] err in
            Task { @MainActor in
                guard let self else { return }
                self.connectAttempt += 1
                self.isConnected = false
                self.isDemoScale = false
                self.isScanning = false
                self.connectingCandidateID = nil
                self.connectedName = ""
                self.lastSampleAt = nil
                if let err {
                    self.statusText = "连接失败：\(err)"
                } else {
                    self.statusText = "未连接直连电子秤"
                }
            }
        }
        transport.onReady = { [weak self] k in
            Task { @MainActor in self?.didBecomeReady(kind: k) }
        }
        transport.onValue = { [weak self] data in
            Task { @MainActor in self?.handleValue(data) }
        }
        transport.onError = { [weak self] msg in
            Task { @MainActor in self?.statusText = msg }
        }
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 150_000_000)
                self?.stepDemoScale()
            }
        }
    }

    var sampleAgeSeconds: TimeInterval {
        guard let last = lastSampleAt else { return 999 }
        return Date().timeIntervalSince(last)
    }

    func startScan() {
        if isDemoScale { disconnectDemoOnly() }
        candidates.removeAll()
        transport.scan()
        isScanning = true
    }

    func stopScan() {
        transport.stopScan()
        isScanning = false
    }

    func connect(candidate: DirectScaleCandidate) {
        disconnectDemoOnly()
        connectAttempt += 1
        let myAttempt = connectAttempt
        isScanning = false
        kind = candidate.kind
        isConnected = false
        connectedName = candidate.name
        lastSampleAt = nil
        connectingCandidateID = candidate.id
        statusText = "正在连接 \(candidate.name)（信号 \(candidate.rssi) dBm）…"
        transport.connect(candidate: candidate)

        // 18 秒连接+订阅超时保护，避免无限卡在“正在连接/未连接”
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 18_000_000_000)
            guard let self else { return }
            guard self.connectAttempt == myAttempt, !self.isConnected else { return }
            self.transport.disconnect()
            self.connectingCandidateID = nil
            if candidate.rssi <= -85 {
                self.statusText = "连接超时：信号偏弱（\(candidate.rssi) dBm）。请把手机靠近电子秤 1 米内、关闭 BOOKOO 官方 App 后重试"
            } else {
                self.statusText = "连接超时：请确认电子秤已开机、未连接 BOOKOO 官方 App 或其他手机（若弹出蓝牙配对框请点允许）"
            }
        }
    }

    func connectDemoScale(kind: DirectScaleKind = .bookoo) {
        connectAttempt += 1
        connectingCandidateID = nil
        transport.disconnect()
        isDemoScale = true
        demoKind = kind
        self.kind = kind
        isConnected = true
        isScanning = false
        connectedName = kind == .bookoo ? "BOOKOO 演示直连秤" : "黑镜 ESP 演示直连秤"
        weightG = 0
        demoCupWeightG = 0
        flowMlS = 0
        batteryPercent = 100
        lastSampleAt = Date()
        statusText = "演示直连秤已连接（支持自动去皮验证）"
    }

    func disconnect() {
        connectAttempt += 1
        connectingCandidateID = nil
        if isDemoScale { disconnectDemoOnly(); return }
        transport.disconnect()
        isConnected = false
        isScanning = false
        connectedName = ""
        lastSampleAt = nil
        statusText = "未连接直连电子秤"
    }

    private func disconnectDemoOnly() {
        guard isDemoScale else { return }
        isDemoScale = false
        isConnected = false
        connectedName = ""
        lastSampleAt = nil
        statusText = "未连接直连电子秤"
    }

    private func didBecomeReady(kind: DirectScaleKind) {
        self.kind = kind
        isConnected = true
        isDemoScale = false
        isScanning = false
        connectingCandidateID = nil
        timemoreStream.reset()
        lastTareVerified = false
        statusText = "\(kind.title) 已连接"
        let intervals = BookooCodec.initializationIntervals
        Task { [weak self] in
            guard let self else { return }
            if kind == .bookoo {
                for (idx, item) in BookooCodec.initialization.enumerated() {
                    guard self.isConnected else { return }
                    let ms = idx < intervals.count ? intervals[idx] : item.delayMs
                    try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
                    guard !Task.isCancelled, self.isConnected else { return }
                    self.transport.write(item.data)
                }
            } else {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard self.isConnected else { return }
                self.transport.write(TimemoreCodec.readBattery)
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard self.isConnected else { return }
                self.transport.write(TimemoreCodec.readUnit)
            }
        }
    }

    private func handleValue(_ data: Data) {
        if kind == .bookoo {
            guard let s = BookooCodec.decode(data) else { return }
            weightG = s.weightG
            flowMlS = s.flowMlS
            if let b = s.batteryPercent { batteryPercent = b }
            lastSampleAt = Date()
        } else {
            for msg in timemoreStream.push(data) {
                switch msg {
                case .weight(let w, let f, _, let overloaded):
                    if !overloaded { weightG = w }
                    flowMlS = f
                    lastSampleAt = Date()
                case .battery(let pct): batteryPercent = pct
                case .unit: break
                case .ack(let cmd, let success):
                    if cmd == 0x0D { lastTareAckSuccess = success }
                case .unknown: break
                }
            }
        }
    }

    /// 发送去皮并验证新鲜零位（优先回执或接近 0g 的新样本），供手动和闭环启动前调用。
    func tare() async -> Bool {
        lastTareVerified = false
        if isDemoScale {
            demoCupWeightG = 0
            weightG = 0
            lastSampleAt = Date()
            lastTareVerified = true
            return true
        }
        guard isConnected else { return false }
        tareCounter += 1
        let mySeq = tareCounter
        lastTareAckSuccess = false
        let started = Date()
        transport.write(kind == .timemoreESP ? TimemoreCodec.tareESP : (kind == .bookoo ? BookooCodec.tare : TimemoreCodec.tareStandard))

        for _ in 0..<18 {
            try? await Task.sleep(nanoseconds: 150_000_000)
            if mySeq != tareCounter || !isConnected { return false }
            let age = Date().timeIntervalSince(lastSampleAt ?? .distantPast)
            let hasFresh = lastSampleAt.map { $0 >= started } ?? false
            if hasFresh && age < 2.0 && abs(weightG) <= 2.0 {
                lastTareVerified = true
                return true
            }
            if lastTareAckSuccess && abs(weightG) <= 3.0 {
                lastTareVerified = true
                return true
            }
        }
        if abs(weightG) <= 1.5 && sampleAgeSeconds < 1.2 {
            lastTareVerified = true
            return true
        }
        return false
    }

    private func stepDemoScale() {
        guard isDemoScale, let provider = machineWeightProvider else { return }
        let real = provider()
        demoCupWeightG += max(0, real.flow) * 0.92 * 0.15
        weightG = demoCupWeightG + Double.random(in: -0.03...0.03)
        flowMlS = max(0, real.flow)
        lastSampleAt = Date()
    }
}
