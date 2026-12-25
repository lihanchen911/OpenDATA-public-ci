import OpenDATACore
import Foundation
import CoreBluetooth

struct DiscoveredMachine: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
    var lastSeen: Date
    var isLikelyData: Bool

    var shortID: String { String(id.uuidString.prefix(8)) }
}

/// 只负责 CoreBluetooth 字节管道，所有回调都在主队列触发。协议与队列调度在 MachineManager。
final class WendougeeBLETransport: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    var onCentralState: ((CBManagerState) -> Void)?
    var onDiscovered: ((DiscoveredMachine) -> Void)?
    var onConnected: ((UUID, String) -> Void)?
    var onDisconnected: ((UUID, Error?) -> Void)?
    var onReady: ((UUID) -> Void)?
    var onModbusData: ((Data) -> Void)?
    var onControlData: ((Data) -> Void)?
    var onError: ((String) -> Void)?

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var modbusChar: CBCharacteristic?
    private var controlChar: CBCharacteristic?
    private var pendingModbusWrites: [Data] = []
    private var pendingControlWrites: [Data] = []
    private var modbusWriteInFlight = false
    private var controlWriteInFlight = false
    private var readyNotified = false

    private let serviceCBUUID = CBUUID(string: WDG.serviceUUID)
    private let modbusUUID = CBUUID(string: WDG.modbusCharUUID)
    private let controlUUID = CBUUID(string: WDG.controlCharUUID)

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: DispatchQueue.main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: true])
    }

    var isPoweredOn: Bool { central.state == .poweredOn }
    var isScanning: Bool { central.isScanning }
    var stateDescription: String {
        switch central.state {
        case .poweredOn: return "蓝牙已开启"
        case .poweredOff: return "请开启手机蓝牙"
        case .unauthorized: return "蓝牙权限未授予（请到系统设置允许 OpenDATA 使用蓝牙）"
        case .unsupported: return "本设备不支持 BLE"
        case .resetting: return "蓝牙重置中"
        default: return "蓝牙初始化中"
        }
    }

    func startScan() {
        guard central.state == .poweredOn else { onError?(stateDescription); return }
        // 同时按服务 UUID 扫描，避免广播包省略本地名时漏掉机器；发现回调再做名称判断。
        central.scanForPeripherals(withServices: [serviceCBUUID], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    func startExpandedScan() {
        guard central.state == .poweredOn else { onError?(stateDescription); return }
        central.scanForPeripherals(withServices: nil, options: nil)
    }

    func stopScan() { if central.isScanning { central.stopScan() } }

    func connect(id: UUID) {
        guard central.state == .poweredOn else { onError?(stateDescription); return }
        var target = peripherals[id]
        if target == nil {
            target = central.retrievePeripherals(withIdentifiers: [id]).first
        }
        guard let p = target else { onError?("找不到该蓝牙设备，请重新扫描"); return }
        stopScan()
        cleanupCharacteristics()
        central.connect(p, options: nil)
    }

    func disconnect() {
        stopScan()
        if let p = connectedPeripheral { central.cancelPeripheralConnection(p) }
    }

    func forgetPeripherals() {
        if let p = connectedPeripheral { central.cancelPeripheralConnection(p) }
        peripherals.removeAll()
        cleanupCharacteristics()
    }

    func writeModbus(_ data: Data) { enqueueWrites(data, isModbus: true) }
    func writeControl(_ data: Data) { enqueueWrites(data, isModbus: false) }

    private func enqueueWrites(_ data: Data, isModbus: Bool) {
        guard let peripheral = connectedPeripheral, let char = isModbus ? modbusChar : controlChar else { return }
        let type: CBCharacteristicWriteType = char.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        let maxLen = max(20, peripheral.maximumWriteValueLength(for: type))
        var offset = 0
        var chunks: [Data] = []
        while offset < data.count {
            let end = min(offset + maxLen, data.count)
            chunks.append(data.subdata(in: offset..<end))
            offset = end
        }
        guard !chunks.isEmpty else { return }
        if isModbus { pendingModbusWrites.append(contentsOf: chunks) } else { pendingControlWrites.append(contentsOf: chunks) }
        drainQueue(isModbus: isModbus)
    }

    private func drainQueue(isModbus: Bool) {
        while true {
            guard let peripheral = connectedPeripheral else { return }
            guard let char = isModbus ? modbusChar : controlChar else { return }
            let type: CBCharacteristicWriteType = char.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            if isModbus {
                if modbusWriteInFlight { return }
                guard let next = pendingModbusWrites.first else { return }
                if type == .withoutResponse && !peripheral.canSendWriteWithoutResponse { return }
                pendingModbusWrites.removeFirst()
                peripheral.writeValue(next, for: char, type: type)
                if type == .withResponse { modbusWriteInFlight = true; return }
            } else {
                if controlWriteInFlight { return }
                guard let next = pendingControlWrites.first else { return }
                if type == .withoutResponse && !peripheral.canSendWriteWithoutResponse { return }
                pendingControlWrites.removeFirst()
                peripheral.writeValue(next, for: char, type: type)
                if type == .withResponse { controlWriteInFlight = true; return }
            }
        }
    }

    private func cleanupCharacteristics() {
        modbusChar = nil
        controlChar = nil
        pendingModbusWrites.removeAll()
        pendingControlWrites.removeAll()
        modbusWriteInFlight = false
        controlWriteInFlight = false
        readyNotified = false
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        onCentralState?(central.state)
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = (localName?.isEmpty == false ? localName! : (peripheral.name ?? "未知蓝牙设备"))
        let uuids = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map { $0.uuidString.lowercased() } ?? []
        let likely = name.hasPrefix(WDG.namePrefix) || uuids.contains(WDG.serviceUUID.lowercased())
        if uuids.contains(WDG.serviceUUID.lowercased()) == false && !likely {
            // 扩展扫描时只保留名称以 WDG 开头或大概率机器的设备。
            if !name.lowercased().hasPrefix("wdg") { return }
        }
        peripherals[peripheral.identifier] = peripheral
        onDiscovered?(DiscoveredMachine(id: peripheral.identifier, name: name, rssi: RSSI.intValue,
                                        lastSeen: Date(), isLikelyData: likely))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedPeripheral = peripheral
        peripheral.delegate = self
        peripherals[peripheral.identifier] = peripheral
        onConnected?(peripheral.identifier, peripheral.name ?? "WDG_Data")
        peripheral.discoverServices([serviceCBUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        onDisconnected?(peripheral.identifier, error)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        cleanupCharacteristics()
        connectedPeripheral = nil
        onDisconnected?(peripheral.identifier, error)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else { onError?(error!.localizedDescription); return }
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceCBUUID }) else {
            onError?("未发现 DATA-S 主控服务 \(WDG.serviceUUID)")
            return
        }
        peripheral.discoverCharacteristics([modbusUUID, controlUUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil else { onError?(error!.localizedDescription); return }
        for c in service.characteristics ?? [] {
            if c.uuid == modbusUUID { modbusChar = c }
            if c.uuid == controlUUID { controlChar = c }
        }
        guard let mc = modbusChar, let cc = controlChar else {
            onError?("2B10 / 2C10 特征不完整")
            return
        }
        peripheral.setNotifyValue(true, for: mc)
        peripheral.setNotifyValue(true, for: cc)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error { onError?("通知订阅失败：\(error.localizedDescription)"); return }
        if let mc = modbusChar, let cc = controlChar, mc.isNotifying, cc.isNotifying, !readyNotified {
            readyNotified = true
            onReady?(peripheral.identifier)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        let isModbus = characteristic.uuid == modbusUUID
        if isModbus { modbusWriteInFlight = false } else { controlWriteInFlight = false }
        if let error {
            if isModbus { pendingModbusWrites.removeAll() } else { pendingControlWrites.removeAll() }
            onError?("蓝牙写入失败：\(error.localizedDescription)")
            return
        }
        drainQueue(isModbus: isModbus)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error { return }
        let data = characteristic.value ?? Data()
        if characteristic.uuid == modbusUUID { onModbusData?(data) }
        else if characteristic.uuid == controlUUID { onControlData?(data) }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        drainQueue(isModbus: true)
        drainQueue(isModbus: false)
    }

}
