import Foundation
import CoreBluetooth
import OpenDATACore

struct Motto80Candidate: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
}

enum Moto80ClientError: LocalizedError {
    case notConnected
    case timeout(String)
    case invalidRequest
    case rejected(code: String, message: String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "磨豆机尚未完成握手连接"
        case .timeout(let m): return "等待磨豆机响应超时（\(m)），请靠近设备重试"
        case .invalidRequest: return "研磨参数不合法或超出范围"
        case .rejected(let code, let message): return message.isEmpty ? "磨豆机拒绝了请求（\(code)）" : message
        }
    }
}

// MARK: - CoreBluetooth 底层传输（主队列 delegate；与咖啡机/电子秤各自独立 CBCentralManager 共存）

private final class Moto80BLETransport: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var onState: ((Bool) -> Void)?
    var onDiscover: ((Motto80Candidate) -> Void)?
    var onLinkConnected: (() -> Void)?
    var onSubscribed: ((Int) -> Void)? // 参数为建议的分片包最大字节数
    var onDisconnected: ((String?) -> Void)?
    var onValue: ((Data) -> Void)?
    var onWriteError: ((String) -> Void)?
    var onLog: ((String) -> Void)?

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var active: CBPeripheral?
    private var rxChar: CBCharacteristic?
    private var txChar: CBCharacteristic?
    private var pendingServices = 0
    private var writeQueue: [Data] = []
    private var writeInFlight = false
    private var manualDisconnect = false
    private var subscribeHandled = false
    private var linkUp = false
    private var wantsScan = false
    private var diagnosticUUIDs: [String] = []

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: DispatchQueue.main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    var isScanning: Bool { central.state == .poweredOn && central.isScanning }

    func scan() {
        guard central.state == .poweredOn else {
            wantsScan = true
            onState?(false)
            onLog?("等待蓝牙开启/授权后自动开始扫描 Motto80…")
            return
        }
        wantsScan = true
        if !central.isScanning {
            // Custom Service 不在广播包内，必须全量扫描后按名称过滤（与官方/Decaid 一致）。
            // 开启 AllowDuplicates：名字 "BOOKOO MT80 xxxxxxxx" 较长常在 Scan Response 中晚一包到，
            // 若不允许重复发现，首包无名被过滤后系统可能不再回调导致永远扫不到；上层已对 UI 更新节流防抖。
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        }
    }

    func stopScan() {
        wantsScan = false
        if central.state == .poweredOn, central.isScanning { central.stopScan() }
    }

    private func resetSession() {
        rxChar = nil
        txChar = nil
        pendingServices = 0
        writeQueue.removeAll()
        writeInFlight = false
        subscribeHandled = false
        linkUp = false
        diagnosticUUIDs.removeAll(keepingCapacity: true)
    }

    func connect(peripheralID: UUID) {
        guard central.state == .poweredOn else {
            onDisconnected?("手机蓝牙未开启或未授权")
            return
        }
        let p = peripherals[peripheralID] ?? central.retrievePeripherals(withIdentifiers: [peripheralID]).first
        guard let peripheral = p else {
            onDisconnected?("系统蓝牙缓存中找不到这台磨豆机，请点「扫描」重新发现")
            return
        }
        manualDisconnect = false
        stopScan()
        if let old = active, old.identifier != peripheral.identifier {
            old.delegate = nil
            central.cancelPeripheralConnection(old)
        }
        resetSession()
        active = peripheral
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
    }

    func disconnect() {
        manualDisconnect = true
        stopScan()
        if let p = active {
            p.delegate = nil
            central.cancelPeripheralConnection(p)
        }
        active = nil
        resetSession()
        onDisconnected?(nil)
    }

    private func failSession(_ reason: String) {
        guard active != nil else { return }
        manualDisconnect = true
        if let p = active {
            p.delegate = nil
            central.cancelPeripheralConnection(p)
        }
        active = nil
        resetSession()
        onDisconnected?(reason)
    }

    func enqueueFrames(_ frames: [Data]) {
        guard linkUp || !frames.isEmpty else { return }
        guard active != nil, rxChar != nil else { return }
        writeQueue.append(contentsOf: frames)
        drainWrites()
    }

    private func drainWrites() {
        guard let p = active, let c = rxChar, !writeQueue.isEmpty else { return }
        if c.properties.contains(.write) {
            // 官方推荐 Write with Response 顺序发送 RX 分片，保证分片严格有序
            guard !writeInFlight else { return }
            let next = writeQueue.removeFirst()
            writeInFlight = true
            p.writeValue(next, for: c, type: .withResponse)
        } else {
            while !writeQueue.isEmpty && p.canSendWriteWithoutResponse {
                let next = writeQueue.removeFirst()
                p.writeValue(next, for: c, type: .withoutResponse)
            }
        }
    }

    private func uuidMatches(_ u: CBUUID, _ expected: String) -> Bool {
        canonicalBLEUUID(u.uuidString) == canonicalBLEUUID(expected)
    }

    private func shortID(_ u: CBUUID) -> String {
        String(u.uuidString.prefix(8)).uppercased()
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let on = central.state == .poweredOn
        onState?(on)
        if on, wantsScan { scan() }
        if !on, active != nil { failSession("手机蓝牙已关闭") }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = (localName?.isEmpty == false ? localName! : (peripheral.name ?? ""))
        peripherals[peripheral.identifier] = peripheral
        guard !name.isEmpty, Moto80Protocol.isMotto80Name(name) else { return }
        onDiscover?(Motto80Candidate(id: peripheral.identifier, name: name, rssi: RSSI.intValue))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard active?.identifier == peripheral.identifier else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.delegate = self
        linkUp = true
        onLinkConnected?()
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard active?.identifier == peripheral.identifier else { return }
        active = nil
        resetSession()
        onDisconnected?(error?.localizedDescription ?? "无法连接磨豆机（请关闭 BOOKOO N 官方 App 后重试）")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard active?.identifier == peripheral.identifier else { return }
        let wasManual = manualDisconnect
        active = nil
        resetSession()
        if wasManual {
            onDisconnected?(nil)
        } else {
            onDisconnected?(error?.localizedDescription ?? "磨豆机连接意外断开（可能被其他手机或 BOOKOO N App 占用）")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral == active else { return }
        if let error { failSession("发现 GATT 服务失败：\(error.localizedDescription)"); return }
        let services = peripheral.services ?? []
        guard !services.isEmpty else { failSession("磨豆机未暴露 GATT 服务（若固件低于 v1.2.19.0820 请先用 BOOKOO N 升级）"); return }
        pendingServices = services.count
        for s in services { peripheral.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral == active else { return }
        pendingServices = max(0, pendingServices - 1)
        for c in service.characteristics ?? [] {
            var tags: [String] = []
            if c.properties.contains(.notify) { tags.append("N") }
            if c.properties.contains(.write) { tags.append("W") }
            if c.properties.contains(.writeWithoutResponse) { tags.append("WR") }
            diagnosticUUIDs.append("\(shortID(c.uuid))(\(tags.joined(separator: ",")))")
        }
        if pendingServices == 0 { finishDiscovery(peripheral) }
    }

    private func finishDiscovery(_ peripheral: CBPeripheral) {
        guard peripheral == active else { return }
        let customService = (peripheral.services ?? []).first { uuidMatches($0.uuid, Moto80Protocol.serviceUUID) }
        var foundRx: CBCharacteristic?
        var foundTx: CBCharacteristic?

        if let svc = customService {
            for c in svc.characteristics ?? [] {
                if uuidMatches(c.uuid, Moto80Protocol.rxUUID) { foundRx = c }
                if uuidMatches(c.uuid, Moto80Protocol.txUUID) { foundTx = c }
            }
        }
        // 兜底：若服务分组与固件预期不一致，在已发现特征里按 UUID 精确匹配（UUID 全局唯一）
        if foundRx == nil || foundTx == nil {
            for s in peripheral.services ?? [] {
                for c in s.characteristics ?? [] {
                    if foundRx == nil, uuidMatches(c.uuid, Moto80Protocol.rxUUID) { foundRx = c }
                    if foundTx == nil, uuidMatches(c.uuid, Moto80Protocol.txUUID) { foundTx = c }
                }
            }
        }

        guard let rx = foundRx, let tx = foundTx else {
            let seen = diagnosticUUIDs.prefix(12).joined(separator: " ")
            failSession("未找到 Motto80 收发特征 4d543830-…-0002/0003（已见：\(seen)），请确认固件 ≥ v1.2.19.0820")
            return
        }
        guard rx.properties.contains(.write) || rx.properties.contains(.writeWithoutResponse),
              tx.properties.contains(.notify) || tx.properties.contains(.indicate) else {
            failSession("Motto80 RX/TX 特征属性不满足写/通知要求")
            return
        }

        rxChar = rx
        txChar = tx
        peripheral.setNotifyValue(true, for: tx)

        // 兜底：3.5s 内若状态回调未到达但已订阅成功，则直接进入握手
        Task { @MainActor [weak self, weak peripheral, weak tx] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard let self, let p = peripheral, let t = tx, self.active?.identifier == p.identifier, t === self.txChar, t.isNotifying, !self.subscribeHandled else { return }
            self.subscribeHandled = true
            self.notifySubscribed(p, tx: t)
        }
    }

    private func notifySubscribed(_ peripheral: CBPeripheral, tx: CBCharacteristic) {
        // 对齐官方参考客户端 SAFE_WRITE_PACKET_LEN = 20：默认 ATT MTU 23 下任何平台都安全。
        // 不因高 MTU 放宽到 128 字节，避免固件接收缓冲溢出导致分片丢失、JSON 粘连超时。
        onSubscribed?(20)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == active, uuidMatches(characteristic.uuid, Moto80Protocol.txUUID) else { return }
        if let error {
            failSession("订阅 Motto80 通知失败：\(error.localizedDescription)")
            return
        }
        if characteristic.isNotifying, !subscribeHandled {
            subscribeHandled = true
            notifySubscribed(peripheral, tx: characteristic)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral == active, uuidMatches(characteristic.uuid, Moto80Protocol.txUUID) else { return }
        if error != nil { return }
        if let data = characteristic.value, !data.isEmpty { onValue?(data) }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        writeInFlight = false
        if let error {
            // 分片中途写失败必须清空剩余分片，防止残缺 JSON 与下一条消息粘连
            writeQueue.removeAll()
            onWriteError?(error.localizedDescription)
            return
        }
        drainWrites()
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        drainWrites()
    }
}

// MARK: - Motto80 磨豆机会话与业务管理（@MainActor）

@MainActor
final class DirectGrinderManager: ObservableObject {
    @Published var candidates: [Motto80Candidate] = []
    @Published var isScanning = false
    @Published var bluetoothOn = false
    @Published var isConnecting = false
    @Published var isConnected = false // 完成订阅 + appHello 握手且收到首帧 periodInfo 才算就绪
    @Published var isDemoMode = false
    @Published var connectingID: UUID?
    @Published var connectedName = ""
    @Published var statusText = "未连接 BOOKOO Motto80 磨豆机"
    @Published var lastSampleAt: Date?
    @Published var busyAction: String?

    @Published var periodInfo: Moto80PeriodInfo?
    @Published var baseInfo: Moto80BaseInfo?
    @Published var settings = Moto80GeneSettings()
    @Published var presets: [Moto80Preset] = []
    @Published var tombstones: [Moto80Tombstone] = []
    @Published var isRecycleBinLoading = false
    @Published var sections: [Moto80Section] = []

    /// 由 AppModel 注入，用于全局轻提示
    var onToast: ((String) -> Void)?

    private let transport = Moto80BLETransport()
    private var reassembler = Moto80Reassembler()
    private var sequenceCounter: UInt16 = 0
    private var packetLength = 20
    private var connectAttempt = 0
    private var activePeripheralUUID: UUID?
    var lastConnectedUUIDString: String {
        UserDefaults.standard.string(forKey: "opendata.grinder.lastUUID") ?? ""
    }

    private struct PendingRequest {
        let module: String
        let token: Int
        let continuation: CheckedContinuation<Moto80Response, Error>
    }
    private struct QueuedRequest {
        let module: String
        let payload: Data
        let continuation: CheckedContinuation<Moto80Response, Error>
    }

    private var pendingRequest: PendingRequest?
    private var requestQueue: [QueuedRequest] = []
    private var requestTokenCounter = 0

    // 扫描候选节流（配合 AllowDuplicatesKey=true，防 5–10Hz 广播包触发整页高频刷新）
    private var candidateLastUpdate: [UUID: (date: Date, rssi: Int)] = [:]
    private var lastHeartbeatPublishAt: Date = .distantPast

    // 演示模式内存数据
    private var demoTombstones: [Moto80Tombstone] = []
    private var demoDeletedSeq: Int = 10
    private var demoTimer: Timer?
    private var autoConnectUUID: UUID?

    init() {
        wireTransport()
    }

    private func wireTransport() {
        transport.onState = { [weak self] on in
            Task { @MainActor in
                guard let self else { return }
                self.bluetoothOn = on
                self.isScanning = self.transport.isScanning
            }
        }
        transport.onDiscover = { [weak self] c in
            Task { @MainActor in
                guard let self else { return }
                let now = Date()
                if let idx = self.candidates.firstIndex(where: { $0.id == c.id }) {
                    let prev = self.candidates[idx]
                    let last = self.candidateLastUpdate[c.id]
                    let nameImproved = c.name != prev.name && c.name.count > prev.name.count
                    let due = last.map { now.timeIntervalSince($0.date) >= 1.5 } ?? true
                    let rssiJump = abs(c.rssi - prev.rssi) >= 4
                    if nameImproved || due || rssiJump {
                        if prev != c { self.candidates[idx] = c }
                        self.candidateLastUpdate[c.id] = (now, c.rssi)
                    }
                } else {
                    self.candidates.append(c)
                    self.candidateLastUpdate[c.id] = (now, c.rssi)
                }
                if let target = self.autoConnectUUID, target == c.id, !self.isConnected {
                    self.autoConnectUUID = nil
                    self.connect(candidate: c)
                }
            }
        }
        transport.onLinkConnected = { [weak self] in
            Task { @MainActor in
                guard let self, !self.isDemoMode else { return }
                self.statusText = "已建立蓝牙链路，正在发现服务并订阅 Motto80…"
            }
        }
        transport.onSubscribed = { [weak self] mtuPacket in
            Task { @MainActor in
                self?.didSubscribe(packetLength: mtuPacket)
            }
        }
        transport.onValue = { [weak self] data in
            Task { @MainActor in
                self?.handleNotification(data)
            }
        }
        transport.onWriteError = { [weak self] msg in
            Task { @MainActor in
                guard let self else { return }
                self.failPendingOnly(Moto80ClientError.rejected(code: "WRITE_FAIL", message: "蓝牙写入失败：\(msg)"))
                self.statusText = "写入失败：\(msg)"
            }
        }
        transport.onLog = { [weak self] msg in
            Task { @MainActor in self?.statusText = msg }
        }
        transport.onDisconnected = { [weak self] reason in
            Task { @MainActor in
                self?.handleDisconnected(reason)
            }
        }
    }

    // MARK: 扫描与连接

    func startScan() {
        if isDemoMode { disconnectDemo() }
        candidateLastUpdate.removeAll(keepingCapacity: true)
        if !isConnected { candidates.removeAll() }
        transport.scan()
        isScanning = true
        if !isConnected { statusText = "正在扫描附近的 BOOKOO Motto80（广播名 BOOKOO MT80 …）…" }
    }

    func stopScan() {
        autoConnectUUID = nil
        transport.stopScan()
        isScanning = false
    }

    func connect(candidate: Motto80Candidate) {
        connect(peripheralID: candidate.id, displayName: candidate.name)
    }

    func connect(peripheralID: UUID, displayName: String = "") {
        autoConnectUUID = nil
        if isDemoMode { disconnectDemo() }
        connectAttempt += 1
        let attempt = connectAttempt
        activePeripheralUUID = peripheralID
        isConnecting = true
        isConnected = false
        connectingID = peripheralID
        connectedName = displayName.isEmpty ? "BOOKOO MT80" : displayName
        periodInfo = nil
        lastSampleAt = nil
        presets = []
        tombstones = []
        settings = Moto80GeneSettings()
        sections = []
        resetSessionInternal()
        transport.connect(peripheralID: peripheralID)
        statusText = "正在连接 \(connectedName)…"

        // 15 秒链路 + 订阅超时保护（其中握手订阅后有独立 5 秒判定）
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard let self else { return }
            guard self.connectAttempt == attempt, self.isConnecting, !self.isConnected else { return }
            self.transport.disconnect()
            self.handleDisconnected("连接超时：请确认 Motto80 已开机、未被 BOOKOO N 或其他手机占用，且固件 ≥ v1.2.19.0820")
        }
    }

    /// 快速重连上次连接过的磨豆机：开启短时扫描，发现同一 peripheral UUID 自动连接
    func reconnectLast(peripheralUUIDString: String) {
        guard let uuid = UUID(uuidString: peripheralUUIDString) else {
            startScan()
            return
        }
        autoConnectUUID = uuid
        startScan()
        statusText = "正在查找上次的磨豆机…"
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard let self, self.autoConnectUUID == uuid, !self.isConnected else { return }
            self.autoConnectUUID = nil
            self.stopScan()
            self.statusText = "暂未找到上次的磨豆机，请在列表中手动选择或点「扫描」"
        }
    }

    func disconnect() {
        connectAttempt += 1
        stopScan()
        transport.disconnect()
        handleDisconnected(nil)
    }

    private func resetSessionInternal() {
        reassembler.reset()
        sequenceCounter = 0
        packetLength = 20
        failAllRequests(Moto80ClientError.notConnected)
    }

    private func didSubscribe(packetLength mtuPacket: Int) {
        guard !isDemoMode, transportActiveCheck() else { return }
        packetLength = mtuPacket
        reassembler.reset()
        isConnecting = true
        isConnected = false
        statusText = "已订阅通知，发送 appHello 握手…"

        guard let frames = try? Moto80Protocol.fragment(Moto80Protocol.handshakeData(), sequence: nextSequence(), packetLength: packetLength) else { return }
        transport.enqueueFrames(frames)

        let attempt = connectAttempt
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard let self, self.connectAttempt == attempt, self.isConnecting, !self.isConnected else { return }
            self.transport.disconnect()
            self.handleDisconnected("握手超时（5 秒内未收到 periodInfo 周期广播）：请确认固件 ≥ v1.2.19.0820，并关闭 BOOKOO N App 独占连接")
        }
    }

    private func transportActiveCheck() -> Bool { isConnecting }

    private func handleDisconnected(_ reason: String?) {
        connectAttempt += 1
        isConnected = false
        isConnecting = false
        connectingID = nil
        isScanning = false
        busyAction = nil
        autoConnectUUID = nil
        periodInfo = nil
        lastSampleAt = nil
        tombstones = []
        resetSessionInternal()
        if !isDemoMode {
            if let reason, !reason.isEmpty {
                statusText = reason
            } else {
                connectedName = ""
                statusText = "未连接 BOOKOO Motto80 磨豆机"
            }
        }
    }

    // MARK: 通知处理

    private func handleNotification(_ data: Data) {
        guard !isDemoMode else { return }
        do {
            // 每次 notify 承载一个分片，重组器收齐一条完整 JSON 后返回
            if let complete = try reassembler.feed(data) {
                processCompleteJSON(complete)
            }
        } catch {
            // 单包异常已由重组器重置状态；5Hz 周期广播会在后续包自动恢复
        }
    }

    private func processCompleteJSON(_ complete: Data) {
        guard let msg = Moto80Protocol.parseMessage(complete) else { return }

        if let base = msg.baseInfo, baseInfo != base {
            baseInfo = base
        }

        if let p = msg.periodInfo {
            // 待机 5Hz 广播数值不变时不重复触发 @Published，减少 80% 无效页面重绘；运转参数变化仍实时刷新
            if periodInfo != p { periodInfo = p }
            let now = Date()
            if now.timeIntervalSince(lastHeartbeatPublishAt) >= 1.0 || lastSampleAt == nil {
                lastSampleAt = now
                lastHeartbeatPublishAt = now
            }
            // 同步常规设置缓存（periodInfo 覆盖全部 9 个常规设置字段）
            var s = settings
            s.feedingRpm = p.feedingRpm
            s.bladeGap = p.bladeGap
            s.grindRpm = p.grindRpm
            s.cupDetect = p.cupDetect
            s.brightness = p.brightness
            s.standbySec = p.standbySec
            s.selectPreset = p.selectPreset
            s.autoStop = p.autoStop
            s.fastClean = p.fastClean
            if settings != s { settings = s }

            if !isConnected {
                isConnected = true
                isConnecting = false
                connectingID = nil
                isScanning = false
                UserDefaults.standard.set(self.connectedName, forKey: "opendata.grinder.lastName")
                if let uuid = self.activePeripheralUUID {
                    UserDefaults.standard.set(uuid.uuidString, forKey: "opendata.grinder.lastUUID")
                }
                statusText = "\(self.connectedName) 已连接 · 数据实时刷新中"
                onToast?("已连接磨豆机：\(self.connectedName)")
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    guard let self, self.isConnected, !self.isDemoMode else { return }
                    await self.refreshAll(silent: true)
                }
            }
        }

        if let resp = msg.response {
            handleResponse(resp)
        }
    }

    // MARK: 单在途请求队列（按 module 业务键关联，绝不按 sequence 关联）

    private func nextSequence() -> UInt16 {
        let s = sequenceCounter
        sequenceCounter = sequenceCounter &+ 1
        return s
    }

    private func sendRawRequest(module: String, payload: Data) async throws -> Moto80Response {
        if isDemoMode {
            try? await Task.sleep(nanoseconds: 120_000_000)
            return demoRespond(module: module, requestData: payload)
        }
        guard isConnected else { throw Moto80ClientError.notConnected }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Moto80Response, Error>) in
            requestQueue.append(QueuedRequest(module: module, payload: payload, continuation: cont))
            pumpRequestQueue()
        }
    }

    private func pumpRequestQueue() {
        guard pendingRequest == nil, isConnected, !requestQueue.isEmpty else { return }
        let item = requestQueue.removeFirst()
        guard let frames = try? Moto80Protocol.fragment(item.payload, sequence: nextSequence(), packetLength: packetLength), !frames.isEmpty else {
            item.continuation.resume(throwing: Moto80ClientError.invalidRequest)
            pumpRequestQueue()
            return
        }
        requestTokenCounter += 1
        let token = requestTokenCounter
        pendingRequest = PendingRequest(module: item.module, token: token, continuation: item.continuation)
        transport.enqueueFrames(frames)

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard let self, let cur = self.pendingRequest, cur.token == token else { return }
            self.pendingRequest = nil
            cur.continuation.resume(throwing: Moto80ClientError.timeout(item.module))
            self.pumpRequestQueue()
        }
    }

    private func handleResponse(_ resp: Moto80Response) {
        guard let cur = pendingRequest, cur.module == resp.module else { return }
        pendingRequest = nil
        cur.continuation.resume(returning: resp)
        pumpRequestQueue()
    }

    private func failPendingOnly(_ error: Error) {
        if let cur = pendingRequest {
            pendingRequest = nil
            cur.continuation.resume(throwing: error)
        }
        let queued = requestQueue
        requestQueue.removeAll()
        for q in queued { q.continuation.resume(throwing: error) }
    }

    private func failAllRequests(_ error: Error) {
        failPendingOnly(error)
    }

    private func performBusiness(module: String, payload: Data?) async throws -> Moto80Response {
        guard let payload else { throw Moto80ClientError.invalidRequest }
        let resp = try await sendRawRequest(module: module, payload: payload)
        guard resp.isSuccess else {
            throw Moto80ClientError.rejected(code: resp.errorCode ?? "FAIL", message: humanizeDeviceError(resp))
        }
        return resp
    }

    private func humanizeDeviceError(_ r: Moto80Response) -> String {
        let fieldHint: String
        if let f = r.errorField {
            fieldHint = "（字段 \(f)）"
        } else {
            fieldHint = ""
        }
        switch r.errorCode {
        case "OUT_OF_RANGE": return "参数超出允许范围\(fieldHint)"
        case "INVALID_PARAM": return "参数格式不正确\(fieldHint)"
        case "MISSING_FIELD": return "缺少必要参数\(fieldHint)"
        case "INVALID_STATE": return "磨豆机当前状态不允许操作（如正在研磨/设置中）\(fieldHint)"
        case "CONFLICT": return "数量或下标冲突：预设最多 10 个、下标不可重复\(fieldHint)"
        case "NOT_FOUND", "PRESET_UID_NOT_FOUND": return "目标预设不存在或已被删除"
        case "PRESET_UID_DUPLICATE": return "预设 UID 重复"
        case "PRESET_INDEX_DUPLICATE": return "预设下标与其他预设冲突"
        case "GRIND_SECTION_RANGE_OVERLAP": return "研磨区间范围重叠"
        case "GRIND_SECTION_COUNT_EXCEEDED": return "研磨区间超过 5 个上限"
        case "GENE_SETTING_KEY_UNSUPPORTED": return "当前固件不支持该设置项\(fieldHint)"
        default:
            let msg = r.errorMessage ?? ""
            return msg.isEmpty ? "磨豆机返回错误（\(r.errorCode ?? "未知")）" : "\(msg)（\(r.errorCode ?? "")）"
        }
    }

    // MARK: 对外业务 API

    func refreshAll(silent: Bool = false) async {
        guard isConnected || isDemoMode else { return }
        do {
            let sResp = try await performBusiness(module: "geneSetting", payload: Moto80Protocol.geneSettingGetAll())
            if let s = sResp.settings(merging: settings) { settings = s }
        } catch {
            if !silent { onToast?(error.localizedDescription) }
        }
        do {
            let pResp = try await performBusiness(module: "grindPreset", payload: Moto80Protocol.grindPresetGetAll())
            if let list = pResp.presets() { presets = list }
        } catch {
            if !silent { onToast?(error.localizedDescription) }
        }
        do {
            let secResp = try await performBusiness(module: "grindSection", payload: Moto80Protocol.grindSectionGet())
            if let list = secResp.sections() { sections = list }
        } catch {
            // 部分固件可选字段：区间读取失败不影响主流程
        }
    }

    func refreshPresets() async {
        guard isConnected || isDemoMode else { return }
        if let resp = try? await performBusiness(module: "grindPreset", payload: Moto80Protocol.grindPresetGetAll()),
           let list = resp.presets() {
            presets = list
        }
    }

    /// 设置常规参数（仅接受官方允许字段与范围）；更新后合并回显并等待 periodInfo 确认
    func updateSettings(_ fields: [String: Any], label: String) async throws {
        guard isConnected || isDemoMode else { throw Moto80ClientError.notConnected }
        let payload = Moto80Protocol.geneSettingSet(fields)
        guard payload != nil else { throw Moto80ClientError.invalidRequest }
        busyAction = label
        defer { busyAction = nil }
        do {
            let resp = try await performBusiness(module: "geneSetting", payload: payload)
            if let merged = resp.settings(merging: settings) {
                settings = merged
            }
            // 立即把本机设定应用到展示状态，避免等待下一帧 5Hz 时视觉回跳
            applyLocalSettingsEcho(fields)
        } catch {
            onToast?(error.localizedDescription)
            throw error
        }
    }

    private func applyLocalSettingsEcho(_ fields: [String: Any]) {
        settings = Moto80GeneSettings.merging(fields, into: settings)
        guard var p = periodInfo else { return }
        if let v = Moto80Protocol.intValue(fields["feedingRpm"]) { p.feedingRpm = v }
        if let v = Moto80Protocol.intValue(fields["bladeGap"]) { p.bladeGap = v }
        if let v = Moto80Protocol.intValue(fields["grindRpm"]) { p.grindRpm = v }
        if let v = Moto80Protocol.boolValue(fields["cupDetect"]) { p.cupDetect = v }
        if let v = Moto80Protocol.intValue(fields["brightness"]) { p.brightness = v }
        if let v = Moto80Protocol.intValue(fields["standbySec"]) { p.standbySec = v }
        if let v = Moto80Protocol.intValue(fields["selectPreset"]) { p.selectPreset = v }
        if let v = Moto80Protocol.boolValue(fields["autoStop"]) { p.autoStop = v }
        if let v = Moto80Protocol.boolValue(fields["fastClean"]) { p.fastClean = v }
        periodInfo = p
    }

    func selectPresetSlot(_ index: Int) async throws {
        guard (-1...9).contains(index) else { throw Moto80ClientError.invalidRequest }
        try await updateSettings(["selectPreset": index], label: "切换预设")
    }

    func addPreset(name: String, bladeGap: Int, feedingRpm: Int, grindRpm: Int) async throws {
        guard isConnected || isDemoMode else { throw Moto80ClientError.notConnected }
        busyAction = "新增预设"
        defer { busyAction = nil }
        // 先拉最新预设避免下标冲突
        if !isDemoMode, let resp = try? await performBusiness(module: "grindPreset", payload: Moto80Protocol.grindPresetGetAll()), let list = resp.presets() {
            presets = list
        }
        let usedIndices = Set(presets.map { $0.index })
        var freeIndex = 0
        while usedIndices.contains(freeIndex) && freeIndex < 10 { freeIndex += 1 }
        guard presets.count < 10, freeIndex < 10 else {
            throw Moto80ClientError.rejected(code: "CONFLICT", message: "机器预设已满（最多 10 个），请先删除一个预设")
        }
        let sn = baseInfo?.snCode ?? ""
        let uid = Moto80Protocol.presetUID(
            deviceID: sn.isEmpty ? connectedName : sn,
            timestampMs: UInt64(Date().timeIntervalSince1970 * 1000),
            seed: UInt64(presets.count),
            existingUIDs: Set(presets.map { $0.uid })
        )
        let payload = Moto80Protocol.grindPresetAdd(uid: uid, index: freeIndex, name: name, bladeGap: bladeGap, feedingRpm: feedingRpm, grindRpm: grindRpm)
        do {
            _ = try await performBusiness(module: "grindPreset", payload: payload)
            await refreshPresets()
            onToast?("已保存预设到磨豆机")
        } catch {
            onToast?(error.localizedDescription)
            throw error
        }
    }

    func editPreset(_ original: Moto80Preset, name: String, bladeGap: Int, feedingRpm: Int, grindRpm: Int) async throws {
        busyAction = "保存预设"
        defer { busyAction = nil }
        let payload = Moto80Protocol.grindPresetUpdate(uid: original.uid, name: name, bladeGap: bladeGap, feedingRpm: feedingRpm, grindRpm: grindRpm)
        do {
            _ = try await performBusiness(module: "grindPreset", payload: payload)
            await refreshPresets()
            onToast?("预设「\(original.name)」已更新")
        } catch {
            onToast?(error.localizedDescription)
            throw error
        }
    }

    func deletePreset(_ preset: Moto80Preset) async throws {
        busyAction = "删除预设"
        defer { busyAction = nil }
        do {
            _ = try await performBusiness(module: "grindPreset", payload: Moto80Protocol.grindPresetDelete(uid: preset.uid))
            await refreshPresets()
            await refreshTombstones(silent: true)
            onToast?("已删除「\(preset.name)」，可在回收站恢复")
        } catch {
            onToast?(error.localizedDescription)
            throw error
        }
    }

    /// 查询磨豆机垃圾箱中的已删除预设（官方 §10.6）
    func refreshTombstones(silent: Bool = false) async {
        guard isConnected || isDemoMode else { return }
        isRecycleBinLoading = true
        defer { isRecycleBinLoading = false }
        if isDemoMode {
            tombstones = demoTombstones.sorted { $0.deletedSeq > $1.deletedSeq }
            return
        }
        do {
            let resp = try await performBusiness(module: "grindPreset", payload: Moto80Protocol.grindPresetGetTombstones())
            if let list = resp.tombstones() { tombstones = list }
        } catch {
            // 低版本固件若不支持 tombstones 查询：静默刷新时不打扰主流程，回收站内手动刷新时给出原因
            if !silent { onToast?(error.localizedDescription) }
        }
    }

    /// 恢复已删除预设到当前列表末尾（官方 §10.7），保留原统计数据
    func restorePreset(_ tomb: Moto80Tombstone) async throws {
        guard isConnected || isDemoMode else { throw Moto80ClientError.notConnected }
        busyAction = "恢复预设"
        defer { busyAction = nil }
        do {
            if !isDemoMode {
                await refreshPresets()
            }
            guard presets.count < 10 else {
                throw Moto80ClientError.rejected(code: "CONFLICT", message: "当前预设已满 10 个，请先删除不需要的预设腾出位置后再恢复")
            }
            _ = try await performBusiness(
                module: "grindPreset",
                payload: Moto80Protocol.grindPresetRestore(uid: tomb.uid, index: presets.count)
            )
            await refreshPresets()
            await refreshTombstones()
            onToast?("已恢复预设「\(tomb.lastName)」到列表末尾")
        } catch {
            onToast?(error.localizedDescription)
            throw error
        }
    }

    // MARK: 演示磨豆机（无硬件时预览全部控制与预设流程）

    func connectDemoGrinder() {
        disconnect()
        isDemoMode = true
        isConnected = true
        isConnecting = false
        isScanning = false
        connectedName = "BOOKOO MT80 DEMO80"
        baseInfo = Moto80BaseInfo(releaseVer: 103111020, snCode: "DEMOSN88001", wifiName: "CoffeeLab-5G")
        var p = Moto80PeriodInfo()
        p.feedingRpm = 45
        p.bladeGap = 235
        p.grindRpm = 800
        p.humidity = 46
        p.devState = "IDLE"
        p.netState = "CONNECTED"
        p.totalGrinds = 326
        p.cupDetect = true
        p.autoStop = true
        p.fastClean = false
        p.brightness = 4
        p.standbySec = 180
        p.selectPreset = -1
        periodInfo = p
        settings = Moto80GeneSettings.merging([
            "feedingRpm": 45, "bladeGap": 235, "grindRpm": 800, "cupDetect": true,
            "brightness": 4, "standbySec": 180, "selectPreset": -1, "autoStop": true, "fastClean": false
        ], into: settings)
        tombstones = []
        demoDeletedSeq = 10
        demoTombstones = [
            Moto80Tombstone(uid: "000000000000000000000000000000d4", lastName: "深烘意式（已删）", deletedSeq: 10, deletedUtcTime: Int(Date().timeIntervalSince1970) - 600, hasStatSlot: true)
        ]
        tombstones = demoTombstones
        presets = [
            Moto80Preset(uid: "000000000000000000000000000000a1", name: "浅烘 SOE", bladeGap: 240, feedingRpm: 45, grindRpm: 900, totalGrinds: 42, index: 0),
            Moto80Preset(uid: "000000000000000000000000000000b2", name: "经典拼配", bladeGap: 185, feedingRpm: 55, grindRpm: 780, totalGrinds: 128, index: 1),
            Moto80Preset(uid: "000000000000000000000000000000c3", name: "手冲", bladeGap: 560, feedingRpm: 60, grindRpm: 1100, totalGrinds: 36, index: 2)
        ]
        sections = [
            Moto80Section(dict: ["name": "意式", "range": [120, 300]]),
            Moto80Section(dict: ["name": "手冲", "range": [450, 700]])
        ].compactMap { $0 }
        lastSampleAt = Date()
        statusText = "演示磨豆机已连接（全部参数与预设可试操作）"
        demoTimer?.invalidate()
        demoTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isDemoMode, var p = self.periodInfo else { return }
                p.humidity = 46 + Int.random(in: -1...1)
                self.periodInfo = p
                self.lastSampleAt = Date()
            }
        }
    }

    private func disconnectDemo() {
        guard isDemoMode else { return }
        demoTimer?.invalidate()
        demoTimer = nil
        isDemoMode = false
        isConnected = false
        isConnecting = false
        connectedName = ""
        periodInfo = nil
        baseInfo = nil
        presets = []
        tombstones = []
        demoTombstones = []
        sections = []
        statusText = "未连接 BOOKOO Motto80 磨豆机"
    }

    private func demoRespond(module: String, requestData: Data) -> Moto80Response {
        guard let root = try? JSONSerialization.jsonObject(with: requestData) as? [String: Any],
              let req = root["request"] as? [String: Any],
              let body = req[module] as? [String: Any] else {
            return Moto80Response(module: module, isSuccess: false, data: nil, errorCode: "INVALID_PARAM", errorMessage: "bad request", errorField: nil)
        }
        let op = (body["op"] as? String) ?? ""
        switch module {
        case "geneSetting":
            if op == "set", let d = body["data"] as? [String: Any] {
                applyLocalSettingsEcho(d)
                return Moto80Response(module: module, isSuccess: true, data: d, errorCode: nil, errorMessage: nil, errorField: nil)
            }
            let all: [String: Any] = [
                "feedingRpm": settings.feedingRpm, "bladeGap": settings.bladeGap, "grindRpm": settings.grindRpm,
                "cupDetect": settings.cupDetect, "brightness": settings.brightness, "standbySec": settings.standbySec,
                "selectPreset": settings.selectPreset, "autoStop": settings.autoStop, "fastClean": settings.fastClean
            ]
            return Moto80Response(module: module, isSuccess: true, data: all, errorCode: nil, errorMessage: nil, errorField: nil)

        case "grindPreset":
            let selector = body["selector"] as? [String: Any]
            if op == "get", selector?["type"] as? String == "tombstones" {
                let arr: [[String: Any]] = demoTombstones.map { t in
                    ["uid": t.uid, "lastName": t.lastName, "deletedSeq": t.deletedSeq, "deletedUtcTime": t.deletedUtcTime, "hasStatSlot": t.hasStatSlot]
                }
                return Moto80Response(module: module, isSuccess: true, data: arr, errorCode: nil, errorMessage: nil, errorField: nil)
            } else if op == "restore", let uid = selector?["value"] as? String,
                      let tIdx = demoTombstones.firstIndex(where: { $0.uid == uid }) {
                guard presets.count < 10 else {
                    return Moto80Response(module: module, isSuccess: false, data: nil, errorCode: "CONFLICT", errorMessage: "preset count exceeded", errorField: "data.index")
                }
                let tomb = demoTombstones.remove(at: tIdx)
                var index = presets.count
                if let d = body["data"] as? [String: Any], let reqIdx = Moto80Protocol.intValue(d["index"]) {
                    index = min(max(0, reqIdx), presets.count)
                }
                let restored = Moto80Preset(uid: uid, name: tomb.lastName, bladeGap: 235, feedingRpm: 50, grindRpm: 850, totalGrinds: 12, index: index)
                presets.insert(restored, at: index)
                for i in 0..<presets.count { presets[i].index = i }
                demoDeletedSeq += 1
                let d: [String: Any] = ["uid": restored.uid, "index": restored.index, "name": restored.name, "bladeGap": restored.bladeGap, "feedingRpm": restored.feedingRpm, "grindRpm": restored.grindRpm, "totalGrinds": restored.totalGrinds]
                return Moto80Response(module: module, isSuccess: true, data: d, errorCode: nil, errorMessage: nil, errorField: nil)
            } else if op == "get" {
                let arr: [[String: Any]] = presets.map { p in
                    ["uid": p.uid, "index": p.index, "name": p.name, "bladeGap": p.bladeGap, "feedingRpm": p.feedingRpm, "grindRpm": p.grindRpm, "totalGrinds": p.totalGrinds]
                }
                return Moto80Response(module: module, isSuccess: true, data: arr, errorCode: nil, errorMessage: nil, errorField: nil)
            } else if op == "add", let d = body["data"] as? [String: Any], let p = Moto80Preset(dict: d) {
                presets.append(p)
                return Moto80Response(module: module, isSuccess: true, data: d, errorCode: nil, errorMessage: nil, errorField: nil)
            } else if op == "update", let sel = body["selector"] as? [String: Any], let uid = sel["value"] as? String,
                      let idx = presets.firstIndex(where: { $0.uid == uid }) {
                var p = presets[idx]
                let d = body["data"] as? [String: Any] ?? [:]
                if let n = d["name"] as? String { p.name = n }
                if let v = Moto80Protocol.intValue(d["bladeGap"]) { p.bladeGap = v }
                if let v = Moto80Protocol.intValue(d["feedingRpm"]) { p.feedingRpm = v }
                if let v = Moto80Protocol.intValue(d["grindRpm"]) { p.grindRpm = v }
                presets[idx] = p
                return Moto80Response(module: module, isSuccess: true, data: d, errorCode: nil, errorMessage: nil, errorField: nil)
            } else if op == "delete", let sel = body["selector"] as? [String: Any], let uid = sel["value"] as? String,
                      let idx = presets.firstIndex(where: { $0.uid == uid }) {
                let removed = presets.remove(at: idx)
                for i in 0..<presets.count { presets[i].index = i }
                demoDeletedSeq += 1
                demoTombstones.insert(Moto80Tombstone(uid: removed.uid, lastName: removed.name, deletedSeq: demoDeletedSeq, deletedUtcTime: Int(Date().timeIntervalSince1970), hasStatSlot: true), at: 0)
                return Moto80Response(module: module, isSuccess: true, data: ["uid": uid], errorCode: nil, errorMessage: nil, errorField: nil)
            }

        case "grindSection":
            let arr = sections.map { ["name": $0.name, "range": [$0.lower, $0.upper]] as [String: Any] }
            return Moto80Response(module: module, isSuccess: true, data: arr, errorCode: nil, errorMessage: nil, errorField: nil)

        default:
            break
        }
        return Moto80Response(module: module, isSuccess: false, data: nil, errorCode: "INVALID_PARAM", errorMessage: "unsupported demo op", errorField: nil)
    }
}
