import Foundation

public struct RegisterWrite: Equatable, Sendable {
    public let address: Int
    public let values: [Int]
    public let usesSingleFunction: Bool

    public init(address: Int, values: [Int], usesSingleFunction: Bool? = nil) {
        self.address = address
        self.values = values
        self.usesSingleFunction = usesSingleFunction ?? (values.count == 1)
    }

    public func frameData() throws -> Data {
        usesSingleFunction && values.count == 1
            ? try ModbusCodec.writeRegister(address: address, value: values[0])
            : try ModbusCodec.writeRegisters(address: address, values: values)
    }
}

public struct ReadbackBlock: Equatable, Sendable {
    public let address: Int
    public let expected: [Int]
    public init(address: Int, expected: [Int]) { self.address = address; self.expected = expected }
}

public struct ProfilePlan: Sendable {
    public let base: Int
    public let format: ProfileFormat
    public let writes: [RegisterWrite]
    public let readback: [ReadbackBlock]
    public let bindExtraWrite: RegisterWrite?

    public init(base: Int, format: ProfileFormat, writes: [RegisterWrite], readback: [ReadbackBlock], bindExtraWrite: RegisterWrite?) {
        self.base = base
        self.format = format
        self.writes = writes
        self.readback = readback
        self.bindExtraWrite = bindExtraWrite
    }
}

public enum ProfileCompiler {
    public static func format(forFirmware firmware: Int?) -> ProfileFormat {
        guard let f = firmware, f > 0 else { return .legacy }
        return f >= 18706 ? .packed : .legacy
    }

    public static func validationErrors(_ profile: BrewProfile, maxPressure: Double = 12.0, maxFlow: Double = 10.0) -> [String] {
        var issues: [String] = []
        if profile.stages.isEmpty || profile.stages.count > 12 {
            issues.append("阶段数需为 1–12 段")
        }
        if !(85...100).contains(profile.brewTempC) {
            issues.append("设定水温需在 85–100°C 之间（当前 \(profile.brewTempC)°C）")
        }
        if !profile.finishValue.isFinite || profile.finishValue <= 0 {
            issues.append("目标液重/水量必须大于 0")
        } else if profile.finishKind == .weight {
            if profile.finishValue < 5 || profile.finishValue > 200 { issues.append("目标液重需在 5–200 g") }
        } else {
            if profile.finishValue < 20 || profile.finishValue > 250 { issues.append("目标水量需在 20–250 mL") }
        }
        for (i, s) in profile.stages.enumerated() {
            let label = "第 \(i + 1) 段"
            if s.duration < 1 || s.duration > 120 { issues.append("\(label)萃取时长需为 1–120 秒整数") }
            if s.waitAfter < 0 || s.waitAfter > 120 { issues.append("\(label)浸泡等待需为 0–120 秒整数") }
            if s.pressure < 0 || s.pressure > maxPressure { issues.append("\(label)压力超出 0–\(Int(maxPressure)) bar") }
            if s.flow < 0 || s.flow > maxFlow { issues.append("\(label)流量超出 0–\(Int(maxFlow)) ml/s") }
            if s.priority == .pressure && (s.pressure * 10).rounded() > 255 { issues.append("\(label)压力编码超界") }
            if s.priority == .flow && (s.flow * 10).rounded() > 255 { issues.append("\(label)流量编码超界") }
        }
        if profile.plannedWallDuration < 5 || profile.plannedWallDuration > 180 {
            issues.append("整杯计划总时长需在 5–180 秒")
        }
        return issues
    }

    public static func buildPlan(profile: BrewProfile, isBinding: Bool = false,
                                 format: ProfileFormat,
                                 finishOverride: (kind: FinishKind, value: Double)? = nil) throws -> ProfilePlan {
        let issues = validationErrors(profile)
        guard issues.isEmpty else { throw ModbusProtocolError.invalidArgument(issues.joined(separator: "；")) }

        let base = isBinding ? WDG.profileBoundBase : WDG.profileWorkingBase
        let modeAddress = isBinding ? WDG.boundProfileModeRegister : WDG.profileModeRegister
        let isWeight = (finishOverride?.kind ?? profile.finishKind) == .weight
        let finishValue = finishOverride?.value ?? profile.finishValue
        let targetInt = Int(finishValue.rounded())
        guard targetInt > 0, targetInt <= 65535 else {
            throw ModbusProtocolError.invalidArgument("目标值超出寄存器范围")
        }

        let header: [Int]
        switch format {
        case .legacy:
            header = [
                isWeight ? 0 : 1,
                1, 1, 1,
                isWeight ? 0 : targetInt,
                isWeight ? targetInt : 0,
                profile.autoLink ? 1 : 0
            ]
        case .packed:
            // Native timed stages: pressureMode(4) + timedStageMode(16) + hasWeight(256)
            let flags = (isWeight ? 0 : 1) | 4 | 16 | 256 | (profile.autoLink ? 512 : 0)
            header = [flags, isWeight ? 0 : targetInt, isWeight ? targetInt : 0, 0, 0, 0, 0, 0]
        }

        var writes: [RegisterWrite] = [RegisterWrite(address: base, values: header, usesSingleFunction: false)]
        var readback: [ReadbackBlock] = [ReadbackBlock(address: base, expected: header)]

        for (i, s) in profile.stages.enumerated() {
            let isLast = i == profile.stages.count - 1
            let isFlow = s.priority == .flow
            let p10 = isFlow ? 0 : Int((s.pressure * 10.0).rounded())
            let f10 = isFlow ? Int((s.flow * 10.0).rounded()) : 0
            let values: [Int]
            switch format {
            case .legacy:
                values = [s.duration, p10, f10, isLast ? 0 : s.waitAfter, isLast ? 1 : 0, isFlow ? 1 : 0]
            case .packed:
                guard (0...255).contains(p10), (0...255).contains(f10) else {
                    throw ModbusProtocolError.invalidArgument("压缩曲线压力/流量编码需为单字节")
                }
                values = [p10 | (f10 << 8), (isLast ? 1 : 0) | (isFlow ? 2 : 0), 0, s.duration, isLast ? 0 : s.waitAfter, 0, 0, 0, 0]
            }
            let address = base + 8 + i * 9
            writes.append(RegisterWrite(address: address, values: values, usesSingleFunction: false))
            readback.append(ReadbackBlock(address: address, expected: values))
        }

        // DATA-S 原生定时阶段模式 real_mode = 2（GeeFlow DATA-S 实测路径）。
        writes.append(RegisterWrite(address: modeAddress, values: [2], usesSingleFunction: true))
        readback.append(ReadbackBlock(address: modeAddress, expected: [2]))

        var bindExtra: RegisterWrite? = nil
        if isBinding {
            bindExtra = RegisterWrite(address: WDG.bindProfileRegister, values: [1], usesSingleFunction: false)
        }
        return ProfilePlan(base: base, format: format, writes: writes, readback: readback, bindExtraWrite: bindExtra)
    }
}

public enum ProfileShareCodec {
    private struct Envelope: Codable {
        var format: String
        var version: Int
        var profile: BrewProfile
    }

    public static func encode(_ profile: BrewProfile, pretty: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        return try encoder.encode(Envelope(format: "OpenDATA.Profile", version: 1, profile: profile))
    }

    public static func decode(_ data: Data) throws -> BrewProfile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let env = try? decoder.decode(Envelope.self, from: data) {
            return env.profile
        }
        if let direct = try? decoder.decode(BrewProfile.self, from: data) {
            return direct
        }
        // 兼容仅给曲线字段的最小 JSON（AI/外部工具常用）。
        let value = try JSONValue.parse(data)
        return try profile(from: value)
    }

    public static func profile(from value: JSONValue) throws -> BrewProfile {
        if let profileObj = value["profile"] { return try self.profile(from: profileObj) }
        guard value.objectValue != nil else {
            throw ModbusProtocolError.invalidArgument("配方 JSON 必须是对象")
        }
        let name = value["name"]?.stringValue ?? "AI 配方"
        let roast = value["roastTag"]?.stringValue ?? value["roast"]?.stringValue ?? "通用"
        let temp = value["brewTempC"]?.intValue ?? value["temperature"]?.intValue ?? 93
        let kindRaw = value["finishKind"]?.stringValue ?? value["targetType"]?.stringValue ?? "weight"
        let kind: FinishKind = (kindRaw == "volume" || kindRaw == "flow" || kindRaw == "ml") ? .volume : .weight
        let finish = value["finishValue"]?.doubleValue ?? value["targetYieldG"]?.doubleValue ?? value["targetWeight"]?.doubleValue ?? 36
        guard let stageArray = value["stages"]?.arrayValue, !stageArray.isEmpty, stageArray.count <= 12 else {
            throw ModbusProtocolError.invalidArgument("stages 需包含 1–12 段")
        }
        var stages: [BrewStage] = []
        for (idx, item) in stageArray.enumerated() {
            let p = item["priority"]?.stringValue ?? (item["flow"]?.doubleValue ?? 0 > 0 ? "flow" : "pressure")
            let priority: StagePriority = (p.lowercased().contains("flow") || p == "流量") ? .flow : .pressure
            let dur = item["duration"]?.intValue ?? Int((item["durationS"]?.doubleValue ?? 10).rounded())
            let pressure = item["pressure"]?.doubleValue ?? item["pressureBar"]?.doubleValue ?? 0
            let flow = item["flow"]?.doubleValue ?? item["flowMlS"]?.doubleValue ?? item["flowMlPerSec"]?.doubleValue ?? 0
            let wait = item["waitAfter"]?.intValue ?? Int((item["wait"]?.doubleValue ?? item["soak"]?.doubleValue ?? 0).rounded())
            stages.append(BrewStage(label: item["label"]?.stringValue ?? "阶段\(idx + 1)",
                                    duration: dur, priority: priority, pressure: pressure, flow: flow, waitAfter: wait))
        }
        return BrewProfile(name: name, notes: value["notes"]?.stringValue ?? value["reason"]?.stringValue ?? "",
                           roastTag: roast, brewTempC: temp, finishKind: kind, finishValue: finish,
                           autoLink: value["autoLink"]?.boolValue ?? false, stages: stages, isAI: true)
    }
}
