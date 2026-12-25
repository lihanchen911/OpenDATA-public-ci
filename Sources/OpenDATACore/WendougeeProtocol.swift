import Foundation

public enum WDG {
    public static let serviceUUID = "00010203-0405-0607-0809-0a0b0c0d1910"
    public static let modbusCharUUID = "00010203-0405-0607-0809-0a0b0c0d2b10"
    public static let controlCharUUID = "00010203-0405-0607-0809-0a0b0c0d2c10"
    public static let namePrefix = "WDG_Data_"

    public static let unitId: UInt8 = 1
    public static let telemetryBase = 1404
    public static let telemetryCount = 22
    public static let statusCoilBase = 182
    public static let statusCoilCount = 24
    public static let configBase = 0
    public static let configCount = 37
    public static let firmwareRegister = 1441
    public static let waterAlarmRegister = 396

    public static let profileWorkingBase = 2048
    public static let profileBoundBase = 2560
    public static let bindProfileRegister = 30
    public static let profileModeRegister = 87
    public static let boundProfileModeRegister = 88

    public static let coilProfileToggle = 150
    public static let coilManualToggle = 154
    public static let coilCleaningToggle = 155
    public static let coilFreeVarToggle = 157

    public static let regBrewTemp = 9
    public static let regSteamTemp = 8
    public static let regSteamBoilerState = 6
    public static let regBrewBoilerState = 7
    public static let regHeatingMode = 22
    public static let regManualBrewTime = 17
    public static let regManualBrewPressure = 19

    public static let regFreeVarPrepare = 15
    public static let freeVarPrepareValue = 4
    public static let regFreeVarTargetBase = 1419
    public static let regFreeVarMode = 1459
}

public enum WeightRegisterSource: String, Codable, CaseIterable, Sendable {
    case automatic
    case reg1415
    case reg1412

    public var label: String {
        switch self {
        case .automatic: return "自动（优先 1415）"
        case .reg1415: return "固定 1415"
        case .reg1412: return "固定 1412"
        }
    }
}

public enum ModbusProtocolError: LocalizedError, Equatable {
    case timeout(String)
    case crcMismatch
    case unexpectedResponse(String)
    case modbusException(UInt8)
    case invalidLength(String)
    case invalidArgument(String)
    case cancelled(String)
    case deviceNotReady(String)
    case verificationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .timeout(let s): return "Modbus 超时：\(s)"
        case .crcMismatch: return "Modbus CRC 校验失败"
        case .unexpectedResponse(let s): return "意外的 Modbus 响应：\(s)"
        case .modbusException(let code): return "Modbus 异常码 \(code)"
        case .invalidLength(let s): return "帧长度错误：\(s)"
        case .invalidArgument(let s): return "参数超出安全范围：\(s)"
        case .cancelled(let s): return "操作已取消：\(s)"
        case .deviceNotReady(let s): return "机器未就绪：\(s)"
        case .verificationFailed(let s): return "回读校验不一致：\(s)"
        }
    }
}

public enum ModbusCodec {
    public static func crc16(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte)
            for _ in 0..<8 {
                if crc & 1 != 0 {
                    crc = (crc >> 1) ^ 0xA001
                } else {
                    crc >>= 1
                }
            }
        }
        return crc
    }

    public static func appendCRC(_ body: [UInt8]) -> Data {
        let crc = crc16(body)
        var out = body
        out.append(UInt8(crc & 0xFF))
        out.append(UInt8((crc >> 8) & 0xFF))
        return Data(out)
    }

    public static func verifyCRC(_ data: Data) -> Bool {
        let b = [UInt8](data)
        guard b.count >= 4 else { return false }
        let expected = crc16(Array(b.dropLast(2)))
        let actual = UInt16(b[b.count - 2]) | (UInt16(b[b.count - 1]) << 8)
        return expected == actual
    }

    public static func readHolding(address: Int, count: Int) throws -> Data {
        guard address >= 0, count >= 1, count <= 125, address + count <= 65536 else {
            throw ModbusProtocolError.invalidArgument("读取寄存器地址/数量")
        }
        return appendCRC([1, 0x03, hi(address), lo(address), hi(count), lo(count)])
    }

    public static func readCoils(address: Int, count: Int) throws -> Data {
        guard address >= 0, count >= 1, count <= 2000, address + count <= 65536 else {
            throw ModbusProtocolError.invalidArgument("读取线圈地址/数量")
        }
        return appendCRC([1, 0x01, hi(address), lo(address), hi(count), lo(count)])
    }

    public static func writeCoil(address: Int, on: Bool) throws -> Data {
        guard address >= 0, address <= 65535 else { throw ModbusProtocolError.invalidArgument("线圈地址") }
        let value: UInt16 = on ? 0xFF00 : 0x0000
        return appendCRC([1, 0x05, hi(address), lo(address), UInt8(value >> 8), UInt8(value & 0xFF)])
    }

    public static func writeRegister(address: Int, value: Int) throws -> Data {
        guard address >= 0, address <= 65535, value >= 0, value <= 65535 else {
            throw ModbusProtocolError.invalidArgument("写入寄存器 \(address)=\(value)")
        }
        return appendCRC([1, 0x06, hi(address), lo(address), hi(value), lo(value)])
    }

    public static func writeRegisters(address: Int, values: [Int]) throws -> Data {
        guard !values.isEmpty, values.count <= 123, address >= 0, address + values.count <= 65536,
              values.allSatisfy({ $0 >= 0 && $0 <= 65535 }) else {
            throw ModbusProtocolError.invalidArgument("批量写寄存器地址 \(address)，数量 \(values.count)")
        }
        var body: [UInt8] = [1, 0x10, hi(address), lo(address), hi(values.count), lo(values.count), UInt8(values.count * 2)]
        for v in values { body.append(hi(v)); body.append(lo(v)) }
        return appendCRC(body)
    }

    private static func hi(_ v: Int) -> UInt8 { UInt8((v >> 8) & 0xFF) }
    private static func lo(_ v: Int) -> UInt8 { UInt8(v & 0xFF) }

    public static func validateFrame(_ frame: Data) throws -> [UInt8] {
        let b = [UInt8](frame)
        guard b.count >= 5 else { throw ModbusProtocolError.invalidLength("少于 5 字节") }
        guard b[0] == WDG.unitId else { throw ModbusProtocolError.unexpectedResponse("站号 \(b[0])") }
        guard verifyCRC(frame) else { throw ModbusProtocolError.crcMismatch }
        let fc = b[1]
        if fc & 0x80 != 0 {
            throw ModbusProtocolError.modbusException(b.count > 2 ? b[2] : 0)
        }
        return b
    }

    public static func parseRegisters(_ frame: Data, expectedCount: Int? = nil) throws -> [Int] {
        let b = try validateFrame(frame)
        guard b[1] == 0x03 else { throw ModbusProtocolError.unexpectedResponse("功能码 0x\(String(b[1], radix: 16))") }
        let byteCount = Int(b[2])
        guard byteCount % 2 == 0, b.count == byteCount + 5 else {
            throw ModbusProtocolError.invalidLength("字节数 \(byteCount)，总帧长 \(b.count)")
        }
        let count = byteCount / 2
        if let expectedCount, count != expectedCount {
            throw ModbusProtocolError.invalidLength("期望 \(expectedCount) 个寄存器，实收 \(count)")
        }
        var words: [Int] = []
        words.reserveCapacity(count)
        for i in 0..<count {
            let idx = 3 + i * 2
            words.append((Int(b[idx]) << 8) | Int(b[idx + 1]))
        }
        return words
    }

    public static func coilBytes(_ frame: Data) throws -> [UInt8] {
        let b = try validateFrame(frame)
        guard b[1] == 0x01 else { throw ModbusProtocolError.unexpectedResponse("线圈功能码 \(b[1])") }
        let byteCount = Int(b[2])
        guard byteCount >= 1, byteCount <= 3, b.count == byteCount + 5 else {
            throw ModbusProtocolError.invalidLength("线圈字节数 \(byteCount)")
        }
        return Array(b[3..<(3 + byteCount)])
    }

    public static func matchesResponse(_ frame: Data, request: Data, expectedFC: UInt8) -> Bool {
        let r = [UInt8](request)
        let f = [UInt8](frame)
        guard r.count >= 6, f.count >= 5, f[0] == WDG.unitId, verifyCRC(frame) else { return false }
        if f[1] == (expectedFC | 0x80) { return f.count == 5 }
        guard f[1] == expectedFC else { return false }
        switch expectedFC {
        case 0x01, 0x03:
            let count = (Int(r[4]) << 8) | Int(r[5])
            let expectedBytes = expectedFC == 0x01 ? (count + 7) / 8 : count * 2
            return f.count == expectedBytes + 5 && Int(f[2]) == expectedBytes
        case 0x05, 0x06, 0x10:
            guard f.count == 8 else { return false }
            return Array(f[2..<6]) == Array(r[2..<6])
        default:
            return false
        }
    }

    public static func parseConfig(_ frame: Data, waterAlarmEnabled: Bool? = nil) throws -> MachineConfig {
        let w = try parseRegisters(frame)
        guard w.count >= 37 else { throw ModbusProtocolError.invalidLength("配置区不足 37 字") }
        var c = MachineConfig()
        c.cleaningTimeS = Double(w[0]) / 10.0
        c.cleaningStandbyS = Double(w[1]) / 10.0
        c.cleaningCount = w[2]
        c.steamBoilerEnabled = w[6] == 0
        c.brewBoilerEnabled = w[7] == 0
        c.steamTempTarget = w[8]
        c.brewTempTarget = w[9]
        c.manualBrewTimeS = Double(w[17]) / 10.0
        c.manualBrewPressureBar = Double(w[19]) / 10.0
        c.heatingModeFullSpeed = w[22] == 1
        if let waterAlarmEnabled { c.waterAlarmEnabled = waterAlarmEnabled }
        return c
    }

    public static func parseTelemetry(_ frame: Data, weightSource: WeightRegisterSource = .automatic) throws -> MachineTelemetry {
        let w = try parseRegisters(frame)
        guard w.count >= 20, w.count <= 30 else { throw ModbusProtocolError.invalidLength("遥测寄存器数 \(w.count) 不在 20...30") }
        var t = MachineTelemetry()
        t.receivedAt = Date()
        t.rawWords = w
        t.elapsedSeconds = Double(w[1]) / 10.0 // 1405 为 0.1s 单位（实机 14.6s 读数 148）
        t.errorCode = w[2] // 1406
        t.steamTempC = Double(w[4]) / 10.0 // 1408
        t.brewTempC = Double(w[5]) / 10.0 // 1409
        t.pressureBar = Double(w[6]) / 10.0 // 1410
        t.volumeMl = Double(w[7]) // 1411
        t.weight1412G = Double(w[8]) / 10.0
        if w.count > 13 { t.shotTimeS = w[13] } // 1417
        t.weight1415G = w.count > 11 ? Double(w[11]) / 10.0 : 0
        t.flowMlS = w.count > 18 ? Double(w[18]) : 0 // 1422 原始 mL/s（非 ×10）
        t.weightRateG = w.count > 19 ? min(max(Double(w[19]) / 10.0, 0), 12.0) : 0
        switch weightSource {
        case .reg1415: t.weightG = t.weight1415G
        case .reg1412: t.weightG = t.weight1412G
        case .automatic:
            t.weightG = (abs(t.weight1415G) > 0.01 || abs(t.weight1412G) <= 0.01) ? t.weight1415G : t.weight1412G
        }
        return t
    }

    public static func parseRunStatus(_ frame: Data) throws -> MachineRunStatus {
        let b = try coilBytes(frame)
        let b0 = Int(b[0])
        let b1 = b.count > 1 ? Int(b[1]) : 0
        if b1 & 0x08 != 0 { return .freeVariable }
        if b0 & 0x0F != 0 { return .profile }
        if b0 & 0x10 != 0 { return .manual }
        if b0 & 0x20 != 0 { return .cleaning }
        if b0 & 0x40 != 0 { return .waterFlow }
        if b0 & 0x80 != 0 { return .cleaning }
        return .idle
    }
}

public struct ModbusStreamReassembler: Sendable {
    private var buffer: [UInt8] = []
    public init() {}

    public mutating func reset() { buffer.removeAll(keepingCapacity: true) }

    public mutating func push(_ data: Data) -> [Data] {
        buffer.append(contentsOf: data)
        var frames: [Data] = []
        while buffer.count >= 3 {
            if buffer[0] != WDG.unitId {
                if let idx = buffer.firstIndex(of: WDG.unitId), idx > 0 {
                    buffer.removeFirst(idx)
                } else {
                    buffer.removeAll(keepingCapacity: true)
                    break
                }
                continue
            }
            let fc = buffer[1]
            var expected = 0
            if fc == 0x01 || fc == 0x02 || fc == 0x03 || fc == 0x04 {
                expected = Int(buffer[2]) + 5
                if expected < 6 || expected > 255 { buffer.removeFirst(); continue }
            } else if fc == 0x05 || fc == 0x06 || fc == 0x0F || fc == 0x10 {
                expected = 8
            } else if fc & 0x80 != 0 {
                expected = 5
            } else {
                buffer.removeFirst()
                continue
            }
            if buffer.count < expected {
                if buffer.count > 512 { buffer.removeFirst() }
                break
            }
            let candidate = Data(buffer.prefix(expected))
            if ModbusCodec.verifyCRC(candidate) {
                frames.append(candidate)
                buffer.removeFirst(expected)
            } else {
                buffer.removeFirst()
            }
        }
        return frames
    }
}

public enum FF55Codec {
    public static func build(cmd: UInt8, payload: [UInt8] = [], standing: UInt16 = 0xFFFF) -> Data {
        let len = payload.count
        var bytes: [UInt8] = [0xFF, 0x55, UInt8((standing >> 8) & 0xFF), UInt8(standing & 0xFF), cmd,
                              UInt8((len >> 8) & 0xFF), UInt8(len & 0xFF)]
        bytes.append(contentsOf: payload)
        let sum = bytes.dropFirst().reduce(0) { ($0 + Int($1)) & 0xFF }
        bytes.append(UInt8(sum))
        return Data(bytes)
    }

    public static var setLanguage: Data { build(cmd: 0x07, payload: [0x01]) }
    public static var scaleSearchQuery: Data { build(cmd: 0x9A, payload: []) }
    public static var scaleScan: Data { build(cmd: 0x82, payload: [1]) }
    public static var scaleStatusRequest: Data { build(cmd: 0x8B, payload: [0]) }
    public static var scaleListRequest: Data { build(cmd: 0x8C, payload: [0]) }

    public static func integrationConnectivity(flags: Int, mask: Int, enabled: Bool) -> Data {
        let updated = enabled ? (flags | mask) : (flags & ~mask)
        return build(cmd: 0x9A, payload: [UInt8(updated & 0xFF)])
    }

    public static func connectAccessory(name: String) -> Data {
        build(cmd: 0x80, payload: Array(name.utf8))
    }

    public static func disconnectAccessory(name: String) -> Data {
        build(cmd: 0x87, payload: Array(name.utf8))
    }

    public static func grindCommand(standing: Int, size: Int, rpm: Int) -> Data {
        let payload: [UInt8] = [
            0, 0, 0, 0, 0, 0,
            UInt8((size >> 8) & 0xFF), UInt8(size & 0xFF),
            UInt8((rpm >> 8) & 0xFF), UInt8(rpm & 0xFF)
        ]
        return build(cmd: 0x20, payload: payload, standing: UInt16(max(0, min(65535, standing))))
    }

    public static func isScaleName(_ name: String) -> Bool {
        let prefixes = ["BOOKOO", "TFY_", "AiLink_", "ECLAIR", "wiseda"]
        return prefixes.contains { name.hasPrefix($0) }
    }

    public static func isGrinderName(_ name: String) -> Bool {
        name.hasPrefix("BGM_") || name.hasPrefix("Milo")
    }

    private static func cleanASCII<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        let filtered = bytes.filter { $0 >= 0x20 && $0 <= 0x7E }
        return String(decoding: filtered, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func parseEvent(_ frame: Data) -> ControlEvent? {
        let b = [UInt8](frame)
        guard b.count >= 8, b[0] == 0xFF, b[1] == 0x55 else { return nil }
        let cmd = b[4]
        let len = (Int(b[5]) << 8) | Int(b[6])
        guard len >= 0, b.count >= 7 + len + 1 else { return nil }
        let data = Array(b[7..<(7 + len)])
        switch cmd {
        case 0x9A:
            return data.first.map { .integrationFlags(Int($0)) }
        case 0x83:
            return data.first.map { .scanStatus($0 == 1) }
        case 0x20:
            guard data.count >= 12 else { return nil }
            let standing = (Int(b[2]) << 8) | Int(b[3])
            return .grinderGrindStatus(standing: standing, status: Int(data[8]))
        case 0x8B:
            guard data.count >= 2 else { return nil }
            let type = data[0]
            let connected = data[1] == 1
            let name = cleanASCII(data[2...])
            if type == 2 { return .scaleStatus(connected ? name : nil) }
            if type == 0 { return .grinderStatus(connected ? name : nil) }
            return nil
        case 0x8C:
            guard data.count >= 2 else { return nil }
            let type = data[0]
            let nameLen = Int(data[1])
            guard nameLen > 0, 2 + nameLen <= data.count else { return nil }
            let name = cleanASCII(data[2..<(2 + nameLen)])
            if type == 0 || isGrinderName(name) { return .grinderFound(name) }
            return .scaleHistory(name)
        case 0x81:
            let name = cleanASCII(data)
            guard !name.isEmpty else { return nil }
            if isGrinderName(name) { return .grinderFound(name) }
            if isScaleName(name) { return .scaleFound(name) }
            return nil
        case 0x80, 0x86:
            let name = cleanASCII(data)
            guard !name.isEmpty else { return nil }
            return isGrinderName(name) ? .grinderConnected(name) : .scaleConnected(name)
        case 0x88:
            let name = cleanASCII(data)
            guard !name.isEmpty else { return nil }
            return isGrinderName(name) ? .grinderDisconnected(name) : .scaleDisconnected(name)
        default:
            return nil
        }
    }
}

public enum ControlEvent: Equatable, Sendable {
    case integrationFlags(Int)
    case scanStatus(Bool)
    case scaleFound(String)
    case scaleHistory(String)
    case scaleConnected(String)
    case scaleDisconnected(String)
    case scaleStatus(String?)
    case grinderFound(String)
    case grinderConnected(String)
    case grinderDisconnected(String)
    case grinderStatus(String?)
    case grinderGrindStatus(standing: Int, status: Int)
}

public struct ControlFrameStream: Sendable {
    private var buffer: [UInt8] = []
    public init() {}

    public mutating func reset() { buffer.removeAll(keepingCapacity: true) }

    public mutating func push(_ data: Data) -> [Data] {
        buffer.append(contentsOf: data)
        var frames: [Data] = []
        while buffer.count >= 8 {
            if buffer[0] != 0xFF || buffer[1] != 0x55 {
                buffer.removeFirst()
                continue
            }
            let total = (Int(buffer[5]) << 8 | Int(buffer[6])) + 8
            if total < 8 || total > 1024 {
                buffer.removeFirst()
                continue
            }
            if buffer.count < total {
                if buffer.count > 2048 { buffer.removeFirst() }
                break
            }
            let sum = buffer[1..<(total - 1)].reduce(0) { ($0 + Int($1)) & 0xFF }
            if UInt8(sum) == buffer[total - 1] {
                frames.append(Data(buffer[0..<total]))
                buffer.removeFirst(total)
            } else {
                buffer.removeFirst()
            }
        }
        return frames
    }
}

extension Data {
    public init?(hexString: String) {
        let cleaned = hexString.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\n", with: "")
        guard cleaned.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }

    public var hexString: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
