import Foundation
import CoreFoundation

// MARK: - BOOKOO Motto80 (MT80) 官方开放 BLE GATT 协议纯函数层
// 依据 BOOKOO 官方开源 SDK：BooKooCode/OpenSource · bookoo_motto80/README.zh-CN.md (MIT)
// 最低兼容固件 v1.2.19.0820 (releaseVer = 102190820)。

public enum Moto80FrameError: Error, Equatable {
    case emptyPayload
    case badMagicOrVersion
    case invalidLength
    case outOfOrderFragment
    case payloadTooLarge
}

public struct Moto80PeriodInfo: Equatable {
    public var feedingRpm: Int = 0
    public var bladeGap: Int = 0
    public var grindRpm: Int = 0
    public var humidity: Int = 0
    public var devState: String = "UNKNOWN"
    public var netState: String = "DISCONNECTED"
    public var totalGrinds: Int = 0
    public var cupDetect: Bool = false
    public var autoStop: Bool = false
    public var fastClean: Bool = false
    public var brightness: Int = 1
    public var standbySec: Int = 60
    public var selectPreset: Int = -1

    public init() {}

    public init?(dict: [String: Any]) {
        // 必须包含核心字段 bladeGap / grindRpm / devState，避免把空字典误判为周期数据
        guard dict["bladeGap"] != nil, dict["grindRpm"] != nil, dict["devState"] != nil else { return nil }
        let d = Moto80PeriodInfo()
        feedingRpm = Moto80Protocol.intValue(dict["feedingRpm"]) ?? d.feedingRpm
        bladeGap = Moto80Protocol.intValue(dict["bladeGap"]) ?? d.bladeGap
        grindRpm = Moto80Protocol.intValue(dict["grindRpm"]) ?? d.grindRpm
        humidity = Moto80Protocol.intValue(dict["humidity"]) ?? d.humidity
        devState = (dict["devState"] as? String) ?? d.devState
        netState = (dict["netState"] as? String) ?? d.netState
        totalGrinds = Moto80Protocol.intValue(dict["totalGrinds"]) ?? d.totalGrinds
        cupDetect = Moto80Protocol.boolValue(dict["cupDetect"]) ?? d.cupDetect
        autoStop = Moto80Protocol.boolValue(dict["autoStop"]) ?? d.autoStop
        fastClean = Moto80Protocol.boolValue(dict["fastClean"]) ?? d.fastClean
        brightness = Moto80Protocol.intValue(dict["brightness"]) ?? d.brightness
        standbySec = Moto80Protocol.intValue(dict["standbySec"]) ?? d.standbySec
        selectPreset = Moto80Protocol.intValue(dict["selectPreset"]) ?? d.selectPreset
    }
}

public struct Moto80BaseInfo: Equatable {
    public var releaseVer: Int
    public var snCode: String
    public var wifiName: String?

    public init(releaseVer: Int, snCode: String, wifiName: String?) {
        self.releaseVer = releaseVer
        self.snCode = snCode
        self.wifiName = wifiName
    }

    public init?(dict: [String: Any]) {
        guard let v = Moto80Protocol.intValue(dict["releaseVer"]) else { return nil }
        releaseVer = v
        snCode = (dict["snCode"] as? String) ?? ""
        wifiName = dict["wifiName"] as? String
    }

    public var firmwareText: String { Moto80Protocol.formatFirmware(releaseVer) }
    public var meetsMinimumFirmware: Bool { releaseVer >= Moto80Protocol.minReleaseVer }
}

public struct Moto80GeneSettings: Equatable {
    public var feedingRpm: Int = 65
    public var bladeGap: Int = 500
    public var grindRpm: Int = 700
    public var cupDetect: Bool = false
    public var brightness: Int = 5
    public var standbySec: Int = 300
    public var selectPreset: Int = -1
    public var autoStop: Bool = true
    public var fastClean: Bool = false

    public init() {}

    public static func merging(_ dict: [String: Any], into base: Moto80GeneSettings) -> Moto80GeneSettings {
        var s = base
        if let v = Moto80Protocol.intValue(dict["feedingRpm"]) { s.feedingRpm = v }
        if let v = Moto80Protocol.intValue(dict["bladeGap"]) { s.bladeGap = v }
        if let v = Moto80Protocol.intValue(dict["grindRpm"]) { s.grindRpm = v }
        if let v = Moto80Protocol.boolValue(dict["cupDetect"]) { s.cupDetect = v }
        if let v = Moto80Protocol.intValue(dict["brightness"]) { s.brightness = v }
        if let v = Moto80Protocol.intValue(dict["standbySec"]) { s.standbySec = v }
        if let v = Moto80Protocol.intValue(dict["selectPreset"]) { s.selectPreset = v }
        if let v = Moto80Protocol.boolValue(dict["autoStop"]) { s.autoStop = v }
        if let v = Moto80Protocol.boolValue(dict["fastClean"]) { s.fastClean = v }
        return s
    }
}

public struct Moto80Preset: Identifiable, Equatable {
    public var uid: String
    public var name: String
    public var bladeGap: Int
    public var feedingRpm: Int
    public var grindRpm: Int
    public var totalGrinds: Int
    public var index: Int

    public var id: String { uid }

    public init(uid: String, name: String, bladeGap: Int, feedingRpm: Int, grindRpm: Int, totalGrinds: Int = 0, index: Int) {
        self.uid = uid
        self.name = name
        self.bladeGap = bladeGap
        self.feedingRpm = feedingRpm
        self.grindRpm = grindRpm
        self.totalGrinds = totalGrinds
        self.index = index
    }

    public init?(dict: [String: Any]) {
        guard let uid = dict["uid"] as? String, !uid.isEmpty,
              let idx = Moto80Protocol.intValue(dict["index"]) else { return nil }
        self.uid = uid
        self.name = (dict["name"] as? String) ?? "预设 \(idx + 1)"
        self.bladeGap = Moto80Protocol.intValue(dict["bladeGap"]) ?? 0
        self.feedingRpm = Moto80Protocol.intValue(dict["feedingRpm"]) ?? 65
        self.grindRpm = Moto80Protocol.intValue(dict["grindRpm"]) ?? 700
        self.totalGrinds = Moto80Protocol.intValue(dict["totalGrinds"]) ?? 0
        self.index = idx
    }
}

/// 磨豆机回收站（垃圾箱）中的已删除预设快照（官方 §10.6 tombstones）
public struct Moto80Tombstone: Identifiable, Equatable {
    public var uid: String
    public var lastName: String
    public var deletedSeq: Int
    public var deletedUtcTime: Int
    public var hasStatSlot: Bool

    public var id: String { uid }

    public init(uid: String, lastName: String, deletedSeq: Int, deletedUtcTime: Int = 0, hasStatSlot: Bool = true) {
        self.uid = uid
        self.lastName = lastName
        self.deletedSeq = deletedSeq
        self.deletedUtcTime = deletedUtcTime
        self.hasStatSlot = hasStatSlot
    }

    public init?(dict: [String: Any]) {
        guard let uid = dict["uid"] as? String, !uid.isEmpty else { return nil }
        self.uid = uid
        let rawName = (dict["lastName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.lastName = rawName.isEmpty ? "未命名预设" : rawName
        self.deletedSeq = Moto80Protocol.intValue(dict["deletedSeq"]) ?? 0
        self.deletedUtcTime = Moto80Protocol.intValue(dict["deletedUtcTime"]) ?? 0
        self.hasStatSlot = Moto80Protocol.boolValue(dict["hasStatSlot"]) ?? true
    }
}

public struct Moto80Section: Identifiable, Equatable {
    public var name: String
    public var lower: Int
    public var upper: Int
    public var id: String { "\(name)-\(lower)-\(upper)" }

    public init?(dict: [String: Any]) {
        guard let name = dict["name"] as? String,
              let arr = dict["range"] as? [Any], arr.count >= 2,
              let lo = Moto80Protocol.intValue(arr[0]),
              let hi = Moto80Protocol.intValue(arr[1]) else { return nil }
        self.name = name
        self.lower = min(lo, hi)
        self.upper = max(lo, hi)
    }
}

public struct Moto80Response {
    public var module: String
    public var isSuccess: Bool
    public var data: Any?
    public var errorCode: String?
    public var errorMessage: String?
    public var errorField: String?

    public init(module: String, isSuccess: Bool, data: Any?, errorCode: String?, errorMessage: String?, errorField: String?) {
        self.module = module
        self.isSuccess = isSuccess
        self.data = data
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.errorField = errorField
    }

    public func settings(merging base: Moto80GeneSettings) -> Moto80GeneSettings? {
        guard isSuccess, let dict = data as? [String: Any] else { return nil }
        return Moto80GeneSettings.merging(dict, into: base)
    }

    public func presets() -> [Moto80Preset]? {
        guard isSuccess, let arr = data as? [Any] else { return nil }
        let list = arr.compactMap { ($0 as? [String: Any]).flatMap { Moto80Preset(dict: $0) } }
        return list.sorted { $0.index < $1.index }
    }

    public func sections() -> [Moto80Section]? {
        guard isSuccess, let arr = data as? [Any] else { return nil }
        return arr.compactMap { ($0 as? [String: Any]).flatMap { Moto80Section(dict: $0) } }
    }

    /// 解析垃圾箱列表；按 deletedSeq 降序排列（最近删除的排在最前）
    public func tombstones() -> [Moto80Tombstone]? {
        guard isSuccess, let arr = data as? [Any] else { return nil }
        let list = arr.compactMap { ($0 as? [String: Any]).flatMap { Moto80Tombstone(dict: $0) } }
        return list.sorted { $0.deletedSeq > $1.deletedSeq }
    }
}

public struct Moto80Incoming {
    public var periodInfo: Moto80PeriodInfo?
    public var baseInfo: Moto80BaseInfo?
    public var response: Moto80Response?

    public var isEmpty: Bool { periodInfo == nil && baseInfo == nil && response == nil }
}

// MARK: - 分片重组器（与官方 mt80_gatt_client.py FrameReassembler 规则一致）

public struct Moto80Reassembler {
    public static let headerSize = 8
    public static let maxMessageLength = 4096
    public static let expirySeconds: TimeInterval = 2.0

    private var sequence: UInt16? = nil
    private var totalLength: Int = 0
    private var payload: [UInt8] = []
    private var lastAt: Date? = nil

    public init() {}

    public mutating func reset() {
        sequence = nil
        totalLength = 0
        payload.removeAll(keepingCapacity: true)
        lastAt = nil
    }

    public mutating func feed(_ packet: Data, now: Date = Date()) throws -> Data? {
        if let last = lastAt, now.timeIntervalSince(last) > Self.expirySeconds {
            reset()
        }
        let b = [UInt8](packet)
        guard b.count > Self.headerSize else {
            reset()
            throw Moto80FrameError.emptyPayload
        }
        let magic = b[0]
        let ver = b[1]
        let seq = UInt16(b[2]) | (UInt16(b[3]) << 8)
        let total = Int(UInt16(b[4]) | (UInt16(b[5]) << 8))
        let offset = Int(UInt16(b[6]) | (UInt16(b[7]) << 8))
        let frag = Array(b[Self.headerSize...])

        guard magic == 0xA5, ver == 0x01 else {
            reset()
            throw Moto80FrameError.badMagicOrVersion
        }
        guard total >= 1, total <= Self.maxMessageLength, offset < total, frag.count <= total - offset else {
            reset()
            throw Moto80FrameError.invalidLength
        }

        if offset == 0 {
            sequence = seq
            totalLength = total
            payload.removeAll(keepingCapacity: true)
            payload.append(contentsOf: frag)
        } else {
            guard sequence == seq, totalLength == total, offset == payload.count else {
                reset()
                throw Moto80FrameError.outOfOrderFragment
            }
            payload.append(contentsOf: frag)
        }

        lastAt = now
        guard payload.count == totalLength else { return nil }
        let completed = Data(payload)
        reset()
        return completed
    }
}

// MARK: - 协议工具与 JSON 请求构造

public enum Moto80Protocol {
    public static let serviceUUID = "4d543830-0001-4b80-8f00-424f4f4b4f4f"
    public static let rxUUID = "4d543830-0002-4b80-8f00-424f4f4b4f4f"
    public static let txUUID = "4d543830-0003-4b80-8f00-424f4f4b4f4f"

    public static let minReleaseVer = 102190820
    public static let maxPresets = 10
    public static let maxNameUTF8Bytes = 32

    public static let grindRpmRange = 500...1500
    public static let feedingRpmRange = 10...65
    public static let bladeGapRange = 0...999
    public static let brightnessRange = 1...5
    public static let standbySecRange = 60...900

    /// 官方广播名 `BOOKOO MT80 xxxxxxxx`，广播包不含 Custom Service UUID，只广播 FFFF 和名称。
    /// Decaid 实机驱动按名称包含 mt80（忽略大小写）匹配。
    public static func isMotto80Name(_ name: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return n.contains("MT80")
    }

    /// releaseVer = 102190820 -> "1.2.19.0820"，102040416 -> "1.2.4.0416"
    public static func formatFirmware(_ releaseVer: Int) -> String {
        let major = releaseVer / 100_000_000
        let minor = (releaseVer / 1_000_000) % 100
        let patch = (releaseVer / 10_000) % 100
        let build = releaseVer % 10_000
        let buildStr = String(format: "%04d", build)
        return "\(major).\(minor).\(patch).\(buildStr)"
    }

    /// 设备端仅支持字母、数字、标点与内置常用汉字；去掉 emoji 等不支持字符并限制 32 UTF-8 字节。
    public static func sanitizePresetName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var out = ""
        for ch in trimmed {
            let scalars = Array(ch.unicodeScalars)
            let ok = scalars.allSatisfy { s in
                let v = s.value
                let isASCII = v >= 0x20 && v <= 0x7E
                let isCJK = v >= 0x4E00 && v <= 0x9FFF
                let isCJKPunct = v >= 0x3000 && v <= 0x303F || v >= 0xFF00 && v <= 0xFFEF
                return isASCII || isCJK || isCJKPunct
            }
            guard ok else { continue }
            if String(out + String(ch)).utf8.count > maxNameUTF8Bytes { break }
            out.append(ch)
        }
        return out
    }

    public static func stateLabel(_ raw: String) -> String {
        switch raw.uppercased() {
        case "IDLE": return "空闲"
        case "GRINDING": return "研磨中"
        case "SETTING": return "设置中"
        case "UPDATING": return "设备更新中"
        case "WARNING": return "告警中"
        case "HIGHSPEEDCLEAN": return "高速清粉中"
        case "BOOTGUIDE": return "开机引导中"
        case "ADJUSTMENTPURGE": return "调磨清粉中"
        case "UNKNOWN": return "未知状态"
        default: return raw.isEmpty ? "未知状态" : raw
        }
    }

    public static func isBusyState(_ raw: String) -> Bool {
        switch raw.uppercased() {
        case "GRINDING", "SETTING", "UPDATING", "HIGHSPEEDCLEAN", "BOOTGUIDE", "ADJUSTMENTPURGE":
            return true
        default:
            return false
        }
    }

    // MARK: JSON 序列化与基础解析

    static func serialize(_ obj: Any) -> Data? {
        guard JSONSerialization.isValidJSONObject(obj) else { return nil }
        return try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])
    }

    public static func buildRequest(_ module: String, body: [String: Any]) -> Data? {
        serialize(["request": [module: body]])
    }

    /// Darwin Foundation 中 NSNumber(0/1) 会因桥接导致 `is Bool` 返回 true，必须用 CFBoolean 类型 ID 精确区分。
    static func isJSONBoolean(_ v: Any) -> Bool {
        if type(of: v) == Bool.self { return true }
        if let n = v as? NSNumber {
            return CFGetTypeID(n as CFTypeRef) == CFBooleanGetTypeID()
        }
        return false
    }

    public static func intValue(_ v: Any?) -> Int? {
        guard let v = v, !isJSONBoolean(v) else { return nil }
        if let i = v as? Int { return i }
        if let n = v as? NSNumber { return n.intValue }
        if let d = v as? Double { return Int(d) }
        if let s = v as? String { return Int(s) }
        return nil
    }

    public static func boolValue(_ v: Any?) -> Bool? {
        guard let v = v, isJSONBoolean(v) else { return nil }
        if let n = v as? NSNumber { return n.boolValue }
        return v as? Bool
    }

    // MARK: 分片编码

    /// 将完整 JSON UTF-8 编码为 GATT 分片包（magic 0xA5, ver 0x01, 小端 seq/total/offset）。
    /// packetLength 为整条分片包字节数，范围 9...512；官方默认 20（每片 12 字节 JSON）。
    public static func fragment(_ payload: Data, sequence: UInt16, packetLength: Int = 20) throws -> [Data] {
        guard !payload.isEmpty, payload.count <= Moto80Reassembler.maxMessageLength else {
            throw Moto80FrameError.payloadTooLarge
        }
        let pkt = (9...512).contains(packetLength) ? packetLength : 20
        let cap = pkt - Moto80Reassembler.headerSize
        let b = [UInt8](payload)
        var out: [Data] = []
        var offset = 0
        let total = b.count
        while offset < total {
            let end = min(total, offset + cap)
            var f = Data()
            f.reserveCapacity(8 + (end - offset))
            f.append(0xA5)
            f.append(0x01)
            f.append(UInt8(sequence & 0xFF))
            f.append(UInt8((sequence >> 8) & 0xFF))
            f.append(UInt8(total & 0xFF))
            f.append(UInt8((total >> 8) & 0xFF))
            f.append(UInt8(offset & 0xFF))
            f.append(UInt8((offset >> 8) & 0xFF))
            f.append(contentsOf: b[offset..<end])
            out.append(f)
            offset = end
        }
        return out
    }

    // MARK: 业务请求

    public static func handshakeData() -> Data {
        buildRequest("appHello", body: ["op": "handshake"])!
    }

    public static func geneSettingGetAll() -> Data {
        buildRequest("geneSetting", body: ["op": "get", "selector": ["type": "all"]])!
    }

    public static func geneSettingGet(keys: [String]) -> Data? {
        buildRequest("geneSetting", body: ["op": "get", "selector": ["type": "keys", "value": keys]])
    }

    public static func validateGeneSettings(_ data: [String: Any]) -> Bool {
        guard !data.isEmpty else { return false }
        let allowed = Set(["feedingRpm", "bladeGap", "grindRpm", "cupDetect", "brightness", "standbySec", "selectPreset", "autoStop", "fastClean"])
        for (k, v) in data {
            guard allowed.contains(k) else { return false }
            switch k {
            case "feedingRpm":
                guard let n = intValue(v), feedingRpmRange.contains(n) else { return false }
            case "bladeGap":
                guard let n = intValue(v), bladeGapRange.contains(n) else { return false }
            case "grindRpm":
                guard let n = intValue(v), grindRpmRange.contains(n) else { return false }
            case "brightness":
                guard let n = intValue(v), brightnessRange.contains(n) else { return false }
            case "standbySec":
                guard let n = intValue(v), standbySecRange.contains(n) else { return false }
            case "selectPreset":
                guard let n = intValue(v), (-1...9).contains(n) else { return false }
            case "cupDetect", "autoStop", "fastClean":
                guard boolValue(v) != nil else { return false }
            default:
                return false
            }
        }
        return true
    }

    public static func geneSettingSet(_ data: [String: Any]) -> Data? {
        guard validateGeneSettings(data) else { return nil }
        return buildRequest("geneSetting", body: ["op": "set", "data": data])
    }

    public static func grindPresetGetAll() -> Data {
        buildRequest("grindPreset", body: ["op": "get", "selector": ["type": "all"]])!
    }

    public static func grindPresetGetTombstones() -> Data {
        buildRequest("grindPreset", body: ["op": "get", "selector": ["type": "tombstones"]])!
    }

    public static func grindSectionGet() -> Data {
        buildRequest("grindSection", body: ["op": "get", "selector": ["type": "all"]])!
    }

    static func isValidUID(_ uid: String) -> Bool {
        guard uid.utf8.count == 32 else { return false }
        return uid.unicodeScalars.allSatisfy { s in
            (s.value >= 0x30 && s.value <= 0x39) || (s.value >= 0x61 && s.value <= 0x66)
        }
    }

    public static func grindPresetAdd(uid: String, index: Int, name: String, bladeGap: Int, feedingRpm: Int, grindRpm: Int) -> Data? {
        let cleanName = sanitizePresetName(name)
        guard isValidUID(uid), (0...9).contains(index),
              !cleanName.isEmpty, cleanName.utf8.count <= maxNameUTF8Bytes,
              bladeGapRange.contains(bladeGap), feedingRpmRange.contains(feedingRpm), grindRpmRange.contains(grindRpm) else { return nil }
        let body: [String: Any] = [
            "op": "add",
            "data": [
                "uid": uid,
                "index": index,
                "name": cleanName,
                "bladeGap": bladeGap,
                "feedingRpm": feedingRpm,
                "grindRpm": grindRpm
            ]
        ]
        return buildRequest("grindPreset", body: body)
    }

    public static func grindPresetUpdate(uid: String, name: String? = nil, bladeGap: Int? = nil, feedingRpm: Int? = nil, grindRpm: Int? = nil) -> Data? {
        guard isValidUID(uid) else { return nil }
        var d: [String: Any] = [:]
        if let name = name {
            let clean = sanitizePresetName(name)
            guard !clean.isEmpty, clean.utf8.count <= maxNameUTF8Bytes else { return nil }
            d["name"] = clean
        }
        if let bladeGap = bladeGap {
            guard bladeGapRange.contains(bladeGap) else { return nil }
            d["bladeGap"] = bladeGap
        }
        if let feedingRpm = feedingRpm {
            guard feedingRpmRange.contains(feedingRpm) else { return nil }
            d["feedingRpm"] = feedingRpm
        }
        if let grindRpm = grindRpm {
            guard grindRpmRange.contains(grindRpm) else { return nil }
            d["grindRpm"] = grindRpm
        }
        guard !d.isEmpty else { return nil }
        return buildRequest("grindPreset", body: ["op": "update", "selector": ["type": "uid", "value": uid], "data": d])
    }

    public static func grindPresetDelete(uid: String) -> Data? {
        guard isValidUID(uid) else { return nil }
        return buildRequest("grindPreset", body: ["op": "delete", "selector": ["type": "uid", "value": uid]])
    }

    /// 恢复已删除预设（官方 §10.7）。index 省略时恢复到当前列表末尾（由设备自动分配）。
    public static func grindPresetRestore(uid: String, index: Int? = nil) -> Data? {
        guard isValidUID(uid) else { return nil }
        var body: [String: Any] = [
            "op": "restore",
            "selector": ["type": "uid", "value": uid]
        ]
        if let index = index {
            guard (0...9).contains(index) else { return nil }
            body["data"] = ["index": index]
        }
        return buildRequest("grindPreset", body: body)
    }

    // MARK: 官方 UID 生成（FNV-1a 64 双哈希 -> 32 位小写 hex）

    public static func presetUID(deviceID: String, timestampMs: UInt64, seed: UInt64, existingUIDs: Set<String> = []) -> String {
        let offsetBasis: UInt64 = 14695981039346656037
        let prime: UInt64 = 1099511628211
        let saltH: [UInt8] = Array("BK-GRIND-DEFAULT-H-V1".utf8)
        let saltL: [UInt8] = Array("BK-GRIND-DEFAULT-L-V1".utf8)

        let hexDigits: [Unicode.Scalar] = Array(deviceID.unicodeScalars.filter { s in
            (s.value >= 0x30 && s.value <= 0x39) || (s.value >= 0x41 && s.value <= 0x46) || (s.value >= 0x61 && s.value <= 0x66)
        })
        func nibble(_ s: Unicode.Scalar) -> UInt8 {
            let v = s.value
            if v <= 0x39 { return UInt8(v - 0x30) }
            if v <= 0x46 { return UInt8(v - 0x41 + 10) }
            return UInt8(v - 0x61 + 10)
        }
        var macBytes = [UInt8](repeating: 0, count: 6)
        if hexDigits.count == 12 {
            for i in 0..<6 { macBytes[i] = (nibble(hexDigits[i * 2]) << 4) | nibble(hexDigits[i * 2 + 1]) }
        }

        func hashWith(_ salt: [UInt8], timestamp: UInt64) -> UInt64 {
            var h = offsetBasis
            for byte in salt { h = (h ^ UInt64(byte)) &* prime }
            for byte in macBytes { h = (h ^ UInt64(byte)) &* prime }
            for i in 0..<8 {
                let byte = UInt8((timestamp >> UInt64(i * 8)) & 0xFF)
                h = (h ^ UInt64(byte)) &* prime
            }
            return h
        }

        func hex16(_ v: UInt64) -> String {
            let s = String(v, radix: 16, uppercase: false)
            return String(repeating: "0", count: max(0, 16 - s.count)) + s
        }

        var attemptSeed = seed
        for _ in 0..<256 {
            let ts = timestampMs &+ attemptSeed
            let high = hashWith(saltH, timestamp: ts)
            var low = hashWith(saltL, timestamp: ts)
            if (high == 0 && low == 0) || (high == 0xFF && low == 0xFF) {
                low ^= 0x9E3779B97F4A7C15
            }
            let uid = hex16(high) + hex16(low)
            if !existingUIDs.contains(uid) { return uid }
            attemptSeed &+= 1
        }
        return hex16(0) + hex16(1)
    }

    // MARK: 通知解析（同一条 JSON 可同时含 periodInfo、baseInfo、response，必须分别处理）

    public static func parseMessage(_ data: Data) -> Moto80Incoming? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var out = Moto80Incoming()

        if let broadcast = root["broadcast"] as? [String: Any] {
            if let p = broadcast["periodInfo"] as? [String: Any] {
                out.periodInfo = Moto80PeriodInfo(dict: p)
            }
            if let b = broadcast["baseInfo"] as? [String: Any] {
                out.baseInfo = Moto80BaseInfo(dict: b)
            }
        }

        if let resp = root["response"] as? [String: Any] {
            // 响应与请求在同一业务对象下返回
            for key in ["geneSetting", "grindPreset", "grindSection"] {
                if let body = resp[key] as? [String: Any] {
                    out.response = makeResponse(module: key, body: body)
                    break
                }
            }
            if out.response == nil, let (k, v) = resp.first(where: { ($0.value as? [String: Any])?["result"] != nil }), let body = v as? [String: Any] {
                out.response = makeResponse(module: k, body: body)
            }
        }

        return out.isEmpty ? nil : out
    }

    private static func makeResponse(module: String, body: [String: Any]) -> Moto80Response {
        let result = (body["result"] as? String) ?? "fail"
        let err = body["error"] as? [String: Any]
        return Moto80Response(
            module: module,
            isSuccess: result == "success",
            data: body["data"],
            errorCode: err?["code"] as? String,
            errorMessage: err?["message"] as? String,
            errorField: err?["field"] as? String
        )
    }
}
