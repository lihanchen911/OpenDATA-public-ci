import Foundation

public enum RoastLevel: String, Codable, CaseIterable, Sendable {
    case light, lightMedium, medium, mediumDark, dark

    public var label: String {
        switch self {
        case .light: return "浅烘"
        case .lightMedium: return "浅中烘"
        case .medium: return "中烘"
        case .mediumDark: return "中深烘"
        case .dark: return "深烘"
        }
    }

    public var targetTimeRange: ClosedRange<Double> {
        switch self {
        case .light: return 27...36
        case .lightMedium: return 26...34
        case .medium: return 25...33
        case .mediumDark: return 23...30
        case .dark: return 20...28
        }
    }
}

public enum ProcessMethod: String, Codable, CaseIterable, Sendable {
    case washed, natural, honey, anaerobic, other

    public var label: String {
        switch self {
        case .washed: return "水洗"
        case .natural: return "日晒"
        case .honey: return "蜜处理"
        case .anaerobic: return "厌氧/特殊发酵"
        case .other: return "其他"
        }
    }
}

public struct BeanProfileInput: Codable, Hashable, Sendable {
    public var beanName: String
    public var roastLevel: RoastLevel
    public var process: ProcessMethod
    public var customProcess: String
    public var doseG: Double
    public var targetYieldG: Double
    public var styleGoal: String
    public var grindNote: String

    public init(beanName: String = "当前咖啡豆", roastLevel: RoastLevel = .lightMedium, process: ProcessMethod = .washed,
                customProcess: String = "", doseG: Double = 18, targetYieldG: Double = 36,
                styleGoal: String = "均衡甜感", grindNote: String = "") {
        self.beanName = beanName
        self.roastLevel = roastLevel
        self.process = process
        self.customProcess = customProcess
        self.doseG = doseG
        self.targetYieldG = targetYieldG
        self.styleGoal = styleGoal
        self.grindNote = grindNote
    }

    public var processLabel: String {
        process == .other && !customProcess.isEmpty ? customProcess : process.label
    }

    public var ratio: Double { doseG > 0 ? targetYieldG / doseG : 2.0 }
}

public struct TuningAdjustment: Sendable {
    public var profile: BrewProfile
    public var changeSummary: String
    public var reason: String
    public var grindAdvice: String
    public var confidence: Double
    public var usedDeterministicFallback: Bool
    public var warnings: [String]

    public init(profile: BrewProfile, changeSummary: String, reason: String, grindAdvice: String,
                confidence: Double, usedDeterministicFallback: Bool = false, warnings: [String] = []) {
        self.profile = profile
        self.changeSummary = changeSummary
        self.reason = reason
        self.grindAdvice = grindAdvice
        self.confidence = confidence
        self.usedDeterministicFallback = usedDeterministicFallback
        self.warnings = warnings
    }
}

public enum ClosedLoopTuner {
    public static func initial(input: BeanProfileInput) -> TuningAdjustment {
        let roast = input.roastLevel
        let target = max(input.doseG * 1.4, min(input.doseG * 2.8, input.targetYieldG > 0 ? input.targetYieldG : input.doseG * 2))
        let temp: Int
        let stages: [BrewStage]
        var reason = ""

        if input.process == .anaerobic {
            temp = roast == .light || roast == .lightMedium ? 92 : 90
            stages = [
                BrewStage(label: "低压浸润", duration: 6, priority: .pressure, pressure: 2.4, waitAfter: 10),
                BrewStage(label: "柔和主萃", duration: 14, priority: .pressure, pressure: 6.2),
                BrewStage(label: "降流收尾", duration: 8, priority: .flow, flow: 1.8)
            ]
            reason = "发酵处理易出苦涩与刺激酸，采用更低预浸压、长浸泡与较早降流收尾。"
        } else if roast == .light || roast == .lightMedium {
            temp = input.process == .washed ? 94 : 93
            if input.styleGoal.contains("明亮") || input.styleGoal.contains("果酸") {
                stages = [
                    BrewStage(label: "快速预浸", duration: 5, priority: .pressure, pressure: 3.4, waitAfter: 6),
                    BrewStage(label: "流量爬升", duration: 6, priority: .flow, flow: 3.8),
                    BrewStage(label: "主萃流", duration: 14, priority: .flow, flow: 3.0),
                    BrewStage(label: "甜感尾段", duration: 8, priority: .flow, flow: 2.2)
                ]
                reason = "浅烘水洗/偏果酸目标：较高水温配合前中段流量穿透，尾段收流减少干涩。"
            } else {
                stages = [
                    BrewStage(label: "低压预浸", duration: 7, priority: .pressure, pressure: 2.8, waitAfter: 8),
                    BrewStage(label: "升压过渡", duration: 4, priority: .pressure, pressure: 6.8),
                    BrewStage(label: "主萃变压", duration: 12, priority: .pressure, pressure: 8.0),
                    BrewStage(label: "尾段降压", duration: 8, priority: .pressure, pressure: 5.4)
                ]
                reason = "浅中烘甜感目标：充分预浸后用中高峰压延长有效萃取，避免尾段过萃苦涩。"
            }
        } else if roast == .medium {
            temp = 93
            stages = [
                BrewStage(label: "预浸", duration: 5, priority: .pressure, pressure: 3.2, waitAfter: 6),
                BrewStage(label: "主萃恒压", duration: 15, priority: .pressure, pressure: 8.5),
                BrewStage(label: "流控收尾", duration: 8, priority: .flow, flow: 2.3)
            ]
            reason = "中烘蜜处理：预浸减少通道后建立稳定主萃压力，尾段流量控制兼顾醇厚度与干净度。"
        } else {
            temp = roast == .dark ? 90 : 91
            stages = [
                BrewStage(label: "短预浸", duration: 4, priority: .pressure, pressure: 3.0, waitAfter: 3),
                BrewStage(label: "降压主萃", duration: 13, priority: .pressure, pressure: roast == .dark ? 7.4 : 8.2),
                BrewStage(label: "尾段柔压", duration: 8, priority: .pressure, pressure: roast == .dark ? 4.5 : 5.8)
            ]
            reason = "中深/深烘：缩短高温高压暴露时间并提前降压，控制木质、焦苦与收敛感。"
        }

        let profile = BrewProfile(name: "初始 · \(input.beanName)", notes: reason, roastTag: roast.label + " · " + input.processLabel,
                                  brewTempC: temp, finishKind: .weight, finishValue: target.rounded(), stages: stages)
        let grind = initialGrindAdvice(roast: roast, process: input.process)
        return TuningAdjustment(profile: profile, changeSummary: "首杯基线：\(stages.count) 段，目标水温 \(temp)°C，目标液重 \(Int(target.rounded()))g",
                                reason: reason, grindAdvice: grind, confidence: 0.62)
    }

    public static func next(current: BrewProfile, lastShot: ShotRecord?, input: BeanProfileInput,
                            feedback: TasteFeedback, historyCount: Int,
                            maxPressureCap: Double = 10.5, maxFlowCap: Double = 7.0,
                            minTemp: Int = 87, maxTemp: Int = 96) -> TuningAdjustment {
        guard let shot = lastShot else { return initial(input: input) }
        var p = current
        p.isAI = false
        p.updatedAt = Date()
        p.name = "闭环 #\(historyCount + 1) · \(input.beanName)"

        let tags = feedback.tags.union(keywords(in: feedback.note))
        let all = tags
        let range = input.roastLevel.targetTimeRange
        let center = (range.lowerBound + range.upperBound) / 2
        let timeDelta = shot.durationS - center
        let targetYield = input.targetYieldG > 0 ? input.targetYieldG : current.finishValue
        let yieldError = shot.measuredYieldG > 0 ? (shot.measuredYieldG - targetYield) / targetYield : 0
        let damping = max(0.35, pow(0.78, Double(max(0, historyCount))))

        let balanced = all.contains("均衡好喝") || (feedback.note.contains("均衡") && all.count <= 1)
        let sour = all.contains("偏酸") || feedback.note.localizedCaseInsensitiveContains("酸")
        let bitter = all.contains("偏苦") || feedback.note.localizedCaseInsensitiveContains("苦")
        let astringent = all.contains("发涩")
        let tooWeak = all.contains("太淡")
        let tooStrong = all.contains("太浓")
        let tooFast = all.contains("流速过快") || timeDelta < -3.0
        let tooSlow = all.contains("流速过慢") || timeDelta > 4.0 || (shot.measuredYieldG > 0 && shot.measuredYieldG < targetYield * 0.8 && shot.durationS > 28)

        if balanced && !sour && !bitter {
            return TuningAdjustment(profile: p, changeSummary: "本杯已进入甜区，保持曲线作为基准（未做无意义改动）",
                                    reason: "你标记为均衡好喝且没有额外负面标签，闭环算法收敛并保持当前配方。",
                                    grindAdvice: "保持当前研磨刻度不变；只需维持相同布粉压粉一致性。",
                                    confidence: 0.88)
        }

        var summary: [String] = []
        var reasons: [String] = []
        var grindAdvice = "优先固定研磨刻度，观察曲线改动效果后再判断研磨。"

        // 1) 研磨流向异常（过快/堵塞）优先处理水流通路，再处理萃取强度。
        if tooFast && !tooSlow {
            for i in p.stages.indices {
                if p.stages[i].priority == .flow {
                    let factor = 1.0 - min(0.18, 0.09 * damping)
                    p.stages[i].flow = clamp((p.stages[i].flow * factor * 10).rounded() / 10, 0.8, maxFlowCap)
                } else {
                    let drop = min(0.8, max(0.2, 0.4 * damping))
                    if i > 0 || p.stages[i].pressure > 4.5 {
                        p.stages[i].pressure = clamp((p.stages[i].pressure - drop) * 10 / 10, 1.5, maxPressureCap)
                        p.stages[i].pressure = round1(p.stages[i].pressure)
                    }
                }
                if i >= max(1, p.stages.count - 3) && i < p.stages.count {
                    p.stages[i].duration = min(45, p.stages[i].duration + 1)
                }
            }
            summary.append("主萃流量/压力下调以延长接触")
            reasons.append("上一把流速偏快（时长 \(String(format: "%.1f", shot.durationS))s，窗口 \(Int(range.lowerBound))–\(Int(range.upperBound))s），先降低粉层扰动与过水速度")
            grindAdvice = "若下一杯物理流速仍明显偏快，建议研磨调细约 2–5 µm（或磨豆机刻度细 1 格）；检查布粉压粉均匀度。"
        } else if tooSlow && !tooFast {
            for i in p.stages.indices {
                if p.stages[i].priority == .flow {
                    p.stages[i].flow = round1(min(maxFlowCap, p.stages[i].flow * (1 + 0.09 * damping)))
                } else if i > 0 {
                    p.stages[i].pressure = round1(min(maxPressureCap, p.stages[i].pressure + max(0.2, 0.35 * damping)))
                }
            }
            if p.stages.first?.waitAfter ?? 0 >= 2 {
                p.stages[0].waitAfter = max(0, p.stages[0].waitAfter - 1)
            }
            summary.append("流量目标上调、预浸浸泡缩短 1s 缓解堵塞")
            reasons.append("上一把偏慢/出液受阻（\(String(format: "%.1f", shot.durationS))s），避免继续升压挤压细粉导致苦涩")
            grindAdvice = "若液重长期达不到目标，建议研磨调粗约 3–6 µm 并检查粉碗是否结块/细粉过多。"
        }

        // 2) 温度与风味方向（水温整数寄存器，单次最多 1°C，防震荡）。
        if sour && !bitter {
            if p.brewTempC < maxTemp {
                p.brewTempC += 1
                summary.append("水温 +1°C 至 \(p.brewTempC)°C")
            }
            if !tooFast && p.finishKind == .weight {
                let newTarget = min(input.targetYieldG * 1.18, p.finishValue + max(1, 2 * damping)).rounded()
                if newTarget != p.finishValue {
                    p.finishValue = newTarget
                    summary.append("目标液重微增至 \(Int(newTarget))g 提升萃取率")
                }
            }
            reasons.append("偏酸提示萃取不足，在温度与有效液重/接触时间上小幅补偿")
            if grindAdvice.hasPrefix("优先") { grindAdvice = "若偏酸伴随流速快，优先把研磨调细少量；偏酸伴随萃取慢则先排查通道。" }
        } else if bitter && !sour {
            if p.brewTempC > minTemp {
                p.brewTempC -= 1
                summary.append("水温 -1°C 至 \(p.brewTempC)°C")
            }
            for i in p.stages.indices {
                let isTail = i >= max(1, p.stages.count - 2)
                if p.stages[i].priority == .pressure && i > 0 {
                    let factor = isTail ? (1.0 - 0.12 * damping) : (1.0 - 0.05 * damping)
                    p.stages[i].pressure = round1(max(1.5, p.stages[i].pressure * factor))
                } else if p.stages[i].priority == .flow && isTail {
                    p.stages[i].flow = round1(max(0.8, p.stages[i].flow * (1.0 - 0.10 * damping)))
                }
            }
            summary.append("峰值与尾段压力/流量提前收敛，降低苦感")
            reasons.append("偏苦提示后段过萃或尾段扰动过强，优先收尾而非猛降压力导致前段失衡")
            grindAdvice = "若仍苦且粉饼很湿散，可略调粗 1–2 µm；若粉饼干硬结块则检查布粉。"
        }

        if astringent {
            for i in p.stages.indices where i > 0 {
                if p.stages[i].priority == .pressure { p.stages[i].pressure = round1(max(1.5, p.stages[i].pressure - 0.35 * damping)) }
                else { p.stages[i].flow = round1(max(0.8, p.stages[i].flow - 0.2 * damping)) }
            }
            summary.append("主萃段整体柔化 0.3 bar 级以减轻涩感")
            reasons.append("涩感常与细粉迁移、压力冲击或后段萃取过度相关")
        }

        // 3) 浓度（粉水比）方向独立微调，单轮幅度 ≤8g。
        if tooWeak || tooStrong {
            let shift = (tooWeak ? -1.0 : 1.0) * min(6.0, max(2.0, targetYield * 0.05 * damping)).rounded()
            let boundedTarget = max(input.targetYieldG * 0.75, min(input.targetYieldG * 1.28, p.finishValue + shift))
            if abs(boundedTarget - p.finishValue) >= 1 {
                p.finishValue = boundedTarget.rounded()
                summary.append("\(tooWeak ? "收窄" : "放宽")粉水比，目标液重调至 \(Int(p.finishValue))g")
            }
            reasons.append(tooWeak ? "口感偏淡，收敛液重提升浓度与甜感密度" : "口感过重/浓腻，适当增加液重拉开浓度")
        }

        if p.finishKind == .volume { p.finishKind = .weight; p.finishValue = input.targetYieldG }

        let warnings = ProfileCompiler.validationErrors(p, maxPressure: maxPressureCap, maxFlow: maxFlowCap)
        let sanitized = ProfileSanitizer.sanitize(p, maxPressure: maxPressureCap, maxFlow: maxFlowCap)
        let changeText = summary.isEmpty ? "结构已适配，保持微调参数" : summary.joined(separator: "；")
        let reasonText = reasons.isEmpty ? "根据上一把曲线与口味标签进行小步迭代。" : reasons.joined(separator: "；")
        return TuningAdjustment(profile: sanitized.profile, changeSummary: changeText, reason: reasonText,
                                grindAdvice: grindAdvice, confidence: historyCount >= 2 ? 0.76 : 0.66,
                                warnings: sanitized.warnings)
    }

    private static func round1(_ v: Double) -> Double { (v * 10).rounded() / 10 }
    private static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double { max(lo, min(hi, v)) }

    private static func keywords(in note: String) -> Set<String> {
        var s: Set<String> = []
        if note.contains("酸") { s.insert("偏酸") }
        if note.contains("苦") { s.insert("偏苦") }
        if note.contains("涩") { s.insert("发涩") }
        if note.contains("淡") { s.insert("太淡") }
        if note.contains("浓") { s.insert("太浓") }
        if note.contains("快") { s.insert("流速过快") }
        if note.contains("慢") { s.insert("流速过慢") }
        if note.contains("均衡") || note.contains("好喝") { s.insert("均衡好喝") }
        return s
    }

    private static func initialGrindAdvice(roast: RoastLevel, process: ProcessMethod) -> String {
        switch roast {
        case .light, .lightMedium:
            return process == .washed ? "起始建议略偏细（比日常意式细 1–2 格），目标首杯 27–36s 出齐目标液重。" : "起始建议中等偏细，防止日晒豆因细粉迁移造成发涩。"
        case .medium:
            return "使用日常意式刻度作为起点，目标首杯 25–33s。"
        case .mediumDark, .dark:
            return "起始建议比日常略粗 1 格左右，目标首杯 20–28s，避免细磨高温带来的焦苦。"
        }
    }
}

public enum ProfileSanitizer {
    public static func sanitize(_ profile: BrewProfile, maxPressure: Double = 12, maxFlow: Double = 8.0) -> (profile: BrewProfile, warnings: [String]) {
        var p = profile
        var warnings: [String] = []
        if p.stages.count > 12 {
            p.stages = Array(p.stages.prefix(12))
            warnings.append("阶段数超过 12 段，已截取前 12 段")
        }
        if p.stages.isEmpty {
            p.stages = [BrewStage(label: "主萃", duration: 25, priority: .pressure, pressure: 8.0)]
            warnings.append("阶段为空，已补入安全单段")
        }
        for i in p.stages.indices {
            let oldDur = p.stages[i].duration
            p.stages[i].duration = max(1, min(60, oldDur))
            if oldDur != p.stages[i].duration { warnings.append("第 \(i + 1) 段时长已限制到 1–60s 整数") }
            let oldWait = p.stages[i].waitAfter
            p.stages[i].waitAfter = max(0, min(30, oldWait))
            if oldWait != p.stages[i].waitAfter { warnings.append("第 \(i + 1) 段浸泡等待已限制到 0–30s") }
            let oldP = p.stages[i].pressure, oldF = p.stages[i].flow
            p.stages[i].pressure = ((max(0, min(maxPressure, oldP))) * 10).rounded() / 10
            p.stages[i].flow = ((max(0, min(maxFlow, oldF))) * 10).rounded() / 10
            if abs(oldP - p.stages[i].pressure) > 0.05 || abs(oldF - p.stages[i].flow) > 0.05 {
                warnings.append("第 \(i + 1) 段目标已按安全上限收拢")
            }
        }
        for i in 0..<(p.stages.count - 1) where p.stages[i].waitAfter == 0 {
            // 允许零浸泡，无需强制插入，仅确保最后一段 wait 写 0。
        }
        p.stages[p.stages.count - 1].waitAfter = 0
        let oldTemp = p.brewTempC
        p.brewTempC = max(85, min(96, p.brewTempC))
        if oldTemp != p.brewTempC { warnings.append("水温已限制在 85–96°C 自动闭环区间") }
        let oldFinish = p.finishValue
        if p.finishKind == .weight {
            p.finishValue = max(10, min(120, p.finishValue.rounded()))
        } else {
            p.finishValue = max(30, min(250, p.finishValue.rounded()))
        }
        if oldFinish != p.finishValue { warnings.append("目标液重/水量已收拢到安全范围") }
        return (p, warnings)
    }
}
