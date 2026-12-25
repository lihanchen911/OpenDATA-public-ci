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
    private var pendingWrites: [Data] = []
    private var kind: DirectScaleKind = .timemoreESP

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

    func stopScan() { if central.isScanning { central.stopScan() } }

    func connect(candidate: DirectScaleCandidate) {
        guard central.state == .poweredOn else { onError?("蓝牙未就绪"); return }
        guard let p = peripherals[candidate.id] ?? central.retrievePeripherals(withIdentifiers: [candidate.id]).first else {
            onError?("找不到该电子秤，请重新扫描"); return
        }
        stopScan()
        if let active { central.cancelPeripheralConnection(active) }
        kind = candidate.kind
        active = p
        p.delegate = self
        central.connect(p, options: nil)
    }

    func disconnect() {
        stopScan()
        if let active { central.cancelPeripheralConnection(active) }
        active = nil
        writeChar = nil
        pendingWrites.removeAll()
    }

    func write(_ data: Data) {
        guard let p = active, let c = writeChar else { return }
        pendingWrites.append(data)
        drain(p, c)
    }

    private func drain(_ p: CBPeripheral, _ c: CBCharacteristic) {
        while !pendingWrites.isEmpty {
            let type: CBCharacteristicWriteType = c.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            if type == .withoutResponse && !p.canSendWriteWithoutResponse { return }
            let next = pendingWrites.removeFirst()
            p.writeValue(next, for: c, type: type)
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onState?(central.state == .poweredOn)
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = (localName?.isEmpty == false ? localName! : (peripheral.name ?? ""))
        guard !name.isEmpty else { return }
        let uuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map { $0.uuidString } ?? []
        let mfg = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        guard let k = DirectScaleClassifier.classify(name: name, serviceUUIDs: uuids, manufacturerData: mfg) else { return }
        peripherals[peripheral.identifier] = peripheral
        onDiscover?(DirectScaleCandidate(id: peripheral.identifier, name: name, kind: k, rssi: RSSI.intValue))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        onConnected?()
        let services: [CBUUID] = [CBUUID(string: TimemoreCodec.serviceUUID), CBUUID(string: BookooCodec.serviceUUID)]
        peripheral.discoverServices(services)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        onDisconnected?(error?.localizedDescription)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        writeChar = nil
        pendingWrites.removeAll()
        if active?.identifier == peripheral.identifier { active = nil }
        onDisconnected?(error?.localizedDescription)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else { onError?(error!.localizedDescription); return }
        for s in peripheral.services ?? [] {
            let uuids = kind == .bookoo ? [CBUUID(string: BookooCodec.notifyUUID), CBUUID(string: BookooCodec.writeUUID)]
                                        : [CBUUID(string: TimemoreCodec.notifyUUID), CBUUID(string: TimemoreCodec.writeUUID)]
            if s.characteristics != nil { peripheral.discoverCharacteristics(uuids, for: s) }
            else { peripheral.discoverCharacteristics(uuids, for: s) }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else { onError?(error!.localizedDescription); return }
        let notifyID = kind == .bookoo ? BookooCodec.notifyUUID.lowercased() : TimemoreCodec.notifyUUID.lowercased()
        let writeID = kind == .bookoo ? BookooCodec.writeUUID.lowercased() : TimemoreCodec.writeUUID.lowercased()
        var notifyChar: CBCharacteristic?
        for c in service.characteristics ?? [] {
            let u = c.uuid.uuidString.lowercased()
            if u == writeID { writeChar = c }
            if u == notifyID { notifyChar = c }
        }
        if let nc = notifyChar { peripheral.setNotifyValue(true, for: nc) }
        if writeChar == nil { onError?("未找到电子秤写入特征") }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error { onError?("电子秤通知订阅失败：\(error.localizedDescription)"); return }
        if characteristic.isNotifying, writeChar != nil { onReady?(kind) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let data = characteristic.value, !data.isEmpty { onValue?(data) }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        if let c = writeChar { drain(peripheral, c) }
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

    private let transport = ScaleBLETransport()
    private var timemoreStream = TimemoreStream()
    private var lastTareAckSuccess = false
    private var tareCounter = 0
    private var demoCupWeightG = 0.0
    private var demoKind: DirectScaleKind = .bookoo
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
            Task { @MainActor in self?.statusText = "电子秤已连接，初始化中…" }
        }
        transport.onDisconnected = { [weak self] err in
            Task { @MainActor in
                guard let self else { return }
                self.isConnected = false
                self.isDemoScale = false
                self.statusText = err.map { "电子秤断开：\($0)" } ?? "电子秤未连接"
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
        if isDemoScale { disconnect() }
        candidates.removeAll()
        transport.scan()
        isScanning = true
    }

    func stopScan() { transport.stopScan(); isScanning = false }

    func connect(candidate: DirectScaleCandidate) {
        disconnectDemoOnly()
        kind = candidate.kind
        transport.connect(candidate: candidate)
    }

    func connectDemoScale(kind: DirectScaleKind = .bookoo) {
        transport.disconnect()
        isDemoScale = true
        demoKind = kind
        self.kind = kind
        isConnected = true
        connectedName = kind == .bookoo ? "BOOKOO 演示直连秤" : "黑镜 ESP 演示直连秤"
        weightG = 0
        demoCupWeightG = 0
        flowMlS = 0
        batteryPercent = 100
        lastSampleAt = Date()
        statusText = "演示直连秤已连接（支持自动去皮验证）"
    }

    func disconnect() {
        if isDemoScale { disconnectDemoOnly(); return }
        transport.disconnect()
        isConnected = false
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
        timemoreStream.reset()
        lastTareVerified = false
        statusText = "\(kind.title) 已连接"
        Task { [weak self] in
            guard let self else { return }
            if kind == .bookoo {
                for item in BookooCodec.initialization {
                    self.transport.write(item.data)
                    try? await Task.sleep(nanoseconds: UInt64(item.delayMs) * 1_000_000)
                }
            } else {
                try? await Task.sleep(nanoseconds: 300_000_000)
                self.transport.write(TimemoreCodec.readBattery)
                try? await Task.sleep(nanoseconds: 250_000_000)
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
        guard isConnected, lastSampleAt != nil else { return false }
        tareCounter += 1
        let mySeq = tareCounter
        lastTareAckSuccess = false
        let started = Date()
        transport.write(kind == .timemoreESP ? TimemoreCodec.tareESP : (kind == .bookoo ? BookooCodec.tare : TimemoreCodec.tareStandard))

        for _ in 0..<18 {
            try? await Task.sleep(nanoseconds: 150_000_000)
            if mySeq != tareCounter { return false }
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
        // 宽松兼容：去皮期间读数已接近零且稳定
        if abs(weightG) <= 1.5 && sampleAgeSeconds < 1.2 {
            lastTareVerified = true
            return true
        }
        return false
    }

    private func stepDemoScale() {
        guard isDemoScale, let provider = machineWeightProvider else { return }
        let real = provider()
        // 模拟真实电子秤：液滴流量积分为杯中累计液重，按去皮键才归零。
        demoCupWeightG += max(0, real.flow) * 0.92 * 0.15
        weightG = demoCupWeightG + Double.random(in: -0.03...0.03)
        flowMlS = max(0, real.flow)
        lastSampleAt = Date()
    }
}
