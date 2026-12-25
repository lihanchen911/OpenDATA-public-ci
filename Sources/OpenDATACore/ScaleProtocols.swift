import Foundation

public enum DirectScaleKind: String, Codable, CaseIterable, Sendable {
    case timemoreESP
    case timemoreStandard
    case bookoo

    public var title: String {
        switch self {
        case .timemoreESP: return "泰摩黑镜 ESP"
        case .timemoreStandard: return "泰摩黑镜（DOT / 新版）"
        case .bookoo: return "BOOKOO 电子秤"
        }
    }
}

public enum TimemoreMessage: Equatable, Sendable {
    case weight(weightG: Double, flowMlS: Double, timerS: Int, overloaded: Bool)
    case battery(percent: Int)
    case unit(Int)
    case ack(command: UInt8, success: Bool)
    case unknown
}

public enum TimemoreCodec {
    public static let serviceUUID = "0000fff0-0000-1000-8000-00805f9b34fb"
    public static let notifyUUID = "0000fff1-0000-1000-8000-00805f9b34fb"
    public static let writeUUID = "0000fff2-0000-1000-8000-00805f9b34fb"

    public static func crc(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for b in bytes {
            crc ^= UInt16(b)
            for _ in 0..<8 {
                crc = crc & 1 != 0 ? (crc >> 1) ^ 0xA001 : (crc >> 1)
            }
        }
        return crc
    }

    public static func command(opcode: UInt8, cmd: UInt8, payload: [UInt8]) -> Data {
        let len = payload.count
        var b: [UInt8] = [0xA5, 0x5A, opcode, cmd, UInt8((len >> 8) & 0xFF), UInt8(len & 0xFF)]
        b.append(contentsOf: payload)
        let c = crc(b)
        // TIMEMORE 协议线上 CRC 高字节在前。
        b.append(UInt8((c >> 8) & 0xFF))
        b.append(UInt8(c & 0xFF))
        return Data(b)
    }

    public static var readBattery: Data { command(opcode: 0x02, cmd: 0x05, payload: []) }
    public static var setGrams: Data { command(opcode: 0x03, cmd: 0x06, payload: [0]) }
    public static var readUnit: Data { command(opcode: 0x02, cmd: 0x06, payload: []) }
    public static var tareStandard: Data { command(opcode: 0x03, cmd: 0x0D, payload: []) }
    public static var tareESP: Data { command(opcode: 0x03, cmd: 0x0D, payload: [0, 0]) }

    private static func be16(_ b: [UInt8], _ i: Int) -> Int { (Int(b[i]) << 8) | Int(b[i + 1]) }
    private static func be32Signed(_ b: [UInt8], _ i: Int) -> Int32 {
        let raw = UInt32(b[i]) << 24 | UInt32(b[i + 1]) << 16 | UInt32(b[i + 2]) << 8 | UInt32(b[i + 3])
        return Int32(bitPattern: raw)
    }

    public static func decode(_ data: Data) -> TimemoreMessage? {
        let b = [UInt8](data)
        guard b.count >= 8, b[0] == 0xA5, b[1] == 0x5A else { return nil }
        let len = be16(b, 4)
        guard len + 8 == b.count else { return nil }
        let op = b[2], cmd = b[3]
        let wireCRC = UInt16(b[b.count - 2]) << 8 | UInt16(b[b.count - 1])
        if !(op == 0x01 && wireCRC == 0) && crc(Array(b.dropLast(2))) != wireCRC { return nil }
        if op == 0x01 && cmd == 0x01 {
            guard len == 9 else { return nil }
            let weightG = Double(be32Signed(b, 6)) / 10.0
            let flowRaw = Int16(bitPattern: UInt16(be16(b, 10)))
            let flow = Double(flowRaw) / 10.0
            let timer = be16(b, 12)
            let overload = b[14] == 1
            guard timer <= 3599, b[14] <= 1 else { return nil }
            return .weight(weightG: weightG, flowMlS: flow, timerS: timer, overloaded: overload)
        }
        if op == 0x01 || op == 0x02 {
            if cmd == 0x05, len == 2, b[7] <= 100 { return .battery(percent: Int(b[7])) }
            if cmd == 0x06, len == 1, b[6] <= 1 { return .unit(Int(b[6])) }
        }
        if op == 0x03 && (cmd == 0x06 || cmd == 0x0D), len == 1, b[6] <= 1 {
            return .ack(command: cmd, success: b[6] == 1)
        }
        return .unknown
    }
}

public struct TimemoreStream: Sendable {
    private var buffer: [UInt8] = []
    public init() {}
    public mutating func reset() { buffer.removeAll(keepingCapacity: true) }

    public mutating func push(_ data: Data) -> [TimemoreMessage] {
        buffer.append(contentsOf: data)
        var out: [TimemoreMessage] = []
        while buffer.count >= 6 {
            if buffer[0] != 0xA5 { buffer.removeFirst(); continue }
            if buffer[1] != 0x5A { buffer.removeFirst(); continue }
            let total = (Int(buffer[4]) << 8 | Int(buffer[5])) + 8
            if total < 8 || total > 256 { buffer.removeFirst(); continue }
            if buffer.count < total { break }
            let chunk = Data(buffer[0..<total])
            if let msg = TimemoreCodec.decode(chunk) {
                if msg != .unknown { out.append(msg) }
                buffer.removeFirst(total)
            } else {
                buffer.removeFirst()
            }
        }
        return out
    }
}

public struct BookooSample: Equatable, Sendable {
    public let weightG: Double
    public let flowMlS: Double
    public let batteryPercent: Int?
}

/// CoreBluetooth 对 16 位标准蓝牙 UUID 的 `uuidString` 返回 4 位短串（如 "FF12" / "0FFE"），
/// 与协议定义的 36 位字符串直接比较会永远不相等。统一规范化为 36 位小写字符串。
public func canonicalBLEUUID(_ raw: String) -> String {
    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if s.count == 4, UInt32(s, radix: 16) != nil {
        return "0000\(s)-0000-1000-8000-00805f9b34fb"
    }
    if s.count == 8, UInt32(s, radix: 16) != nil {
        return "\(s)-0000-1000-8000-00805f9b34fb"
    }
    return s
}

public enum BookooCodec {
    public static let serviceUUID = "00000ffe-0000-1000-8000-00805f9b34fb"
    public static let notifyUUID = "0000ff11-0000-1000-8000-00805f9b34fb"
    public static let writeUUID = "0000ff12-0000-1000-8000-00805f9b34fb"

    /// 与 OpenHOYI BookooScaleProtocolAdapter 一致的绝对触发时刻（ms）
    public static let initialization: [(delayMs: Int, data: Data)] = [
        (500, Data(hexString: "030A02000308")!),
        (1000, Data(hexString: "030A0300141E")!),
        (2000, Data(hexString: "030A08010000")!)
    ]
    /// 相对上一条指令的间隔（ms）：500ms 后发第 1 条，再等 500ms 第 2 条，再等 1000ms 第 3 条
    public static var initializationIntervals: [Int] {
        var prev = 0
        return initialization.map { item in
            let delta = max(0, item.delayMs - prev)
            prev = item.delayMs
            return delta
        }
    }
    public static let tare = Data(hexString: "030A01000008")!

    public static func decode(_ data: Data) -> BookooSample? {
        let b = [UInt8](data)
        guard b.count == 20, b[0] == 3, b[1] == 11 else { return nil }
        let xor = b.reduce(UInt8(0), { $0 ^ $1 })
        guard xor == 0 else { return nil }
        guard b[6] == 43 || b[6] == 45, b[10] == 43 || b[10] == 45 else { return nil }
        let wRaw = (Int(b[7]) << 16) | (Int(b[8]) << 8) | Int(b[9])
        let fRaw = (Int(b[11]) << 8) | Int(b[12])
        let wSign = b[6] == 45 ? -1.0 : 1.0
        let fSign = b[10] == 45 ? -1.0 : 1.0
        let battery = b[13] <= 100 ? Int(b[13]) : nil
        return BookooSample(weightG: Double(wRaw) * wSign / 100.0,
                            flowMlS: Double(fRaw) * fSign / 100.0, batteryPercent: battery)
    }
}

public enum DirectScaleClassifier {
    public static func classify(name: String, serviceUUIDs: [String], manufacturerData: Data?) -> DirectScaleKind? {
        let n = name.lowercased()
        let services = Set(serviceUUIDs.map { canonicalBLEUUID($0) })
        if n.contains("bookoo") { return .bookoo }
        if services.contains(BookooCodec.serviceUUID) { return .bookoo }

        if let m = manufacturerData, m.count >= 2, services.contains(TimemoreCodec.serviceUUID) {
            let a = Int(m[m.startIndex]), b = Int(m[m.index(m.startIndex, offsetBy: 1)])
            if a == 1 || a == 2 {
                if b == 3 { return .timemoreESP }
                if b == 1 || b == 2 { return .timemoreStandard }
            }
        }
        if n.contains("espro") || n.contains("tes015") || n.contains("bm-esp") || n.contains("bm esp") ||
            (n.contains("black mirror") && n.contains("esp")) || (n.contains("black mirror") && n.contains("timemore")) {
            return .timemoreESP
        }
        if n.contains("timemore") || n.contains("tes017") || n.contains("tes016") || n.contains("black mirror") {
            return .timemoreStandard
        }
        return nil
    }
}
