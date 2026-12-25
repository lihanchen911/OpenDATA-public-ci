import Foundation
import OpenDATACore

struct AIChatEntry: Identifiable, Codable {
    var id: UUID = UUID()
    var role: String // user / assistant
    var text: String
    var toolEvents: [String] = []
    var proposalID: UUID? = nil
    var proposalSnapshot: BrewProfile? = nil
    var createdAt: Date = Date()
}

@MainActor
final class AIAssistant: ObservableObject {
    @Published var messages: [AIChatEntry] = []
    @Published var isSending = false
    @Published var statusNote = ""
    @Published var hasAPIKey = false

    weak var app: AppModel?

    private static let keyAccount = "deepseek.apikey"

    init() {
        messages = LocalStore.load([AIChatEntry].self, file: "ai_chat.json", default: [])
        hasAPIKey = !(KeychainStore.read(Self.keyAccount) ?? "").isEmpty
    }

    func getAPIKey() -> String { KeychainStore.read(Self.keyAccount) ?? "" }

    func saveAPIKey(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { KeychainStore.delete(Self.keyAccount); hasAPIKey = false }
        else { KeychainStore.save(trimmed, account: Self.keyAccount); hasAPIKey = true }
    }

    func clearConversation() {
        messages.removeAll()
        persist()
    }

    private func persist() {
        LocalStore.save(Array(messages.suffix(80)), file: "ai_chat.json")
    }

    private func append(_ entry: AIChatEntry) {
        messages.append(entry)
        persist()
    }

    func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending, let app else { return }
        append(AIChatEntry(role: "user", text: trimmed))
        isSending = true
        statusNote = "正在连接模型…"
        defer { isSending = false; statusNote = "" }

        let key = getAPIKey()
        let turnStart = Date()
        var toolEvents: [String] = []

        do {
            let history = messages.suffix(12).map { entry -> [String: Any] in
                ["role": entry.role == "user" ? "user" : "assistant", "content": entry.text]
            }
            var requestMessages: [[String: Any]] = [["role": "system", "content": systemPrompt(app: app)]]
            requestMessages.append(contentsOf: history)

            let answer = try await OpenAICompatibleClient.chat(
                apiKey: key,
                baseURL: app.settings.deepseekBaseURL,
                model: app.settings.deepseekModel,
                initialMessages: requestMessages,
                tools: OpenAICompatibleClient.functionTools(),
                timeout: 65
            ) { [weak self, weak app] name, _, rawArgs in
                guard let app else { return "{\"error\":\"App 已释放\"}" }
                await MainActor.run { self?.statusNote = "AI 正在调用工具：\(name)" }
                let output = await app.executeTool(name: name, argumentsJSON: rawArgs)
                let pretty = self?.toolLabel(name, argsJSON: rawArgs) ?? name
                await MainActor.run {
                    guard let self else { return }
                    if !self.toolEvents.contains(pretty) { self.toolEvents.append(pretty) }
                }
                return output
            }

            let latestProposal = app.proposals.filter { $0.createdAt >= turnStart }.last
            append(AIChatEntry(role: "assistant", text: answer, toolEvents: toolEvents,
                               proposalID: latestProposal?.id, proposalSnapshot: latestProposal?.profile))
        } catch {
            let msg = error.localizedDescription
            append(AIChatEntry(role: "assistant",
                               text: "这次 AI 请求没有完成：\(msg)\n\n提示：你仍可使用曲线页手动编辑，或在【AI 闭环】使用无需联网的本地闭环算法。",
                               toolEvents: toolEvents))
        }
    }

    private func toolLabel(_ name: String, argsJSON: String) -> String {
        switch name {
        case "get_machine_status": return "读取机器实时状态"
        case "list_profiles": return "浏览曲线库"
        case "get_profile_detail": return "读取曲线详情"
        case "get_shot_history": return "读取最近萃取记录"
        case "get_shot_curve": return "读取萃取采样曲线"
        case "propose_profile": return "生成待确认曲线提案"
        case "get_closed_loop_status": return "读取自动闭环状态"
        default: return "调用 \(name)"
        }
    }

    func reviewShot(_ shot: ShotRecord) async throws -> String {
        guard let app else { throw DeepSeekError.badPayload("App 未就绪") }
        let metrics: [String: Any] = [
            "profileName": shot.profileName,
            "beanName": shot.beanName,
            "doseG": shot.doseG,
            "targetYieldG": shot.targetYieldG,
            "measuredYieldG": shot.measuredYieldG,
            "ratio": shot.ratioText,
            "durationS": (shot.durationS * 10).rounded() / 10,
            "peakPressureBar": (shot.peakPressure * 10).rounded() / 10,
            "avgPressureBar": (shot.avgPressure * 10).rounded() / 10,
            "peakFlowMlS": (shot.peakFlow * 100).rounded() / 100,
            "tasteTags": shot.tasteTags,
            "rating": shot.rating,
            "notes": shot.notes
        ]
        let mData = try JSONSerialization.data(withJSONObject: metrics)
        let mStr = String(data: mData, encoding: .utf8) ?? "{}"
        let curveStr = curveSummaryJSON(shot.samples, maxPoints: 70)
        let profileData = try JSONEncoder().encode(shot.profileSnapshot)
        let profileStr = String(data: profileData, encoding: .utf8) ?? "{}"

        let system = """
        你是温豆季 DATA-S 意式萃取曲线复盘师。DATA-S 小冲煮腔、原生压力优先或流量优先阶段（1秒整数时长 + 阶段间浸泡等待秒数），目标可按液重或泵水量结束。
        只依据提供的本次目标曲线与采样数据分析，区分预浸/浸泡、升压或爬流、主萃、尾段降压或降流。注意区分：机器泵水体积(ml)与杯中液重(g)、机身转发秤重量与未连接秤时的零读数、压力优先段的流量由粉层阻力决定。
        请用简体中文给出 3 段简明结论：①这杯数据呈现的特征与可能成因；②最值得保留或警惕的一段（用具体秒数和数值引用）；③下一杯最多 2–3 个可执行调整（写明压力 bar / 流量 ml/s / 浸泡秒 / 水温 °C / 目标液重的具体方向，并注明何时更应优先改研磨而非改曲线）。不要空泛套话。
        """
        return try await OpenAICompatibleClient.chat(
            apiKey: getAPIKey(), baseURL: app.settings.deepseekBaseURL, model: app.settings.deepseekModel,
            initialMessages: [
                ["role": "system", "content": system],
                ["role": "user", "content": "目标曲线：\(profileStr)\n测量摘要：\(mStr)\n采样曲线(JSON数组,含time,pressure,flow,weight,temp)：\(curveStr)"]
            ],
            tools: nil, timeout: 55
        )
    }

    func proposeClosedLoopAI(input: BeanProfileInput, current: BrewProfile?, lastShot: ShotRecord?,
                             feedback: TasteFeedback, iteration: Int) async throws -> TuningAdjustment {
        guard let app else { throw DeepSeekError.badPayload("App 未就绪") }
        let maxP = app.settings.maxAutoPressure
        let context: [String: Any] = [
            "beanName": input.beanName,
            "roast": input.roastLevel.label,
            "process": input.processLabel,
            "doseG": input.doseG,
            "targetYieldG": input.targetYieldG,
            "styleGoal": input.styleGoal,
            "grindNote": input.grindNote,
            "iteration": iteration,
            "tasteTags": Array(feedback.tags),
            "tasteNote": feedback.note,
            "lastShotSummary": lastShot.map {
                "时长\($0.durationS)s, 液重\($0.measuredYieldG)g(目标\($0.targetYieldG)g), 峰值压力\($0.peakPressure)bar, 平均压力\($0.avgPressure)bar, 标签\($0.tasteTags.joined(separator: ","))"
            } ?? "首杯，无历史"
        ]
        let ctxStr = String(data: (try? JSONSerialization.data(withJSONObject: context)) ?? Data(), encoding: .utf8) ?? "{}"
        let currentStr = current.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? "null"

        let system = """
        你是温豆季 DATA-S 变压/变流意式曲线设计器。只输出严格 JSON（不要 Markdown 代码块），结构：
        {"name":"…","brewTempC":92,"finishKind":"weight","finishValue":36,"roastTag":"…","notes":"…","changeSummary":"本轮相对上轮的改动","reason":"为什么这样调","grindAdvice":"给用户的研磨建议","stages":[{"label":"预浸","duration":6,"priority":"pressure","pressure":3.0,"flow":0,"waitAfter":6},{"label":"主萃","duration":14,"priority":"flow","pressure":0,"flow":2.8,"waitAfter":0}]}
        机器约束：1–12 段，每段 duration 为 1–60 秒整数；waitAfter 为 0–30 秒整数（最后一段系统自动写 0）；priority 只能是 pressure 或 flow；pressure 单位 bar 范围 0–\(maxP)，flow 单位 ml/s 范围 0–7.0；brewTempC 为 87–96 的整数（机型寄存器只接收整数水温）；目标液重 finishValue 一般 20–70g（不要超 120g）。
        设计原则：按豆子烘焙度、处理法、口味反馈个性化设计，不要机械套用固定三段模板；压力优先段的 flow 字段写 0，流量优先段的 pressure 字段写 0；浅烘水洗可更高水温与流控穿透，深烘与厌氧发酵宜低扰动并早收尾。单轮调整要克制（小步迭代防震荡），若上一把已好不要大改。这是两条互斥执行轴（pressure / flow）的原生定时阶段，不是手冲注水段数。
        """
        let text = try await OpenAICompatibleClient.chat(
            apiKey: getAPIKey(), baseURL: app.settings.deepseekBaseURL, model: app.settings.deepseekModel,
            initialMessages: [
                ["role": "system", "content": system],
                ["role": "user", "content": "豆子与上一把信息：\(ctxStr)\n当前曲线JSON：\(currentStr)\n请给出下一轮曲线。"]
            ],
            tools: nil, jsonMode: true, timeout: 28
        )
        guard let data = text.data(using: .utf8) else { throw DeepSeekError.badPayload("空响应") }
        let cleaned = text.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanData = cleaned.data(using: .utf8) ?? data
        let json = try JSONValue.parse(cleanData)
        let rawProfile = try ProfileShareCodec.profile(from: json)
        let sanitized = ProfileSanitizer.sanitize(rawProfile, maxPressure: maxP, maxFlow: 7.0).profile
        let issues = ProfileCompiler.validationErrors(sanitized, maxPressure: maxP, maxFlow: 7.0)
        guard issues.isEmpty else { throw DeepSeekError.badPayload("AI 曲线校验未过：\(issues.joined(separator: "；"))") }
        let changeSummary = json["changeSummary"]?.stringValue ?? json["profile"]?["changeSummary"]?.stringValue ?? "AI 曲线更新"
        let reason = json["reason"]?.stringValue ?? json["notes"]?.stringValue ?? "AI 根据上一把曲线与口味生成"
        let grind = json["grindAdvice"]?.stringValue ?? "维持研磨刻度，先看曲线改动结果"
        return TuningAdjustment(profile: sanitized, changeSummary: changeSummary, reason: reason, grindAdvice: grind, confidence: 0.8)
    }

    private func curveSummaryJSON(_ samples: [BrewSample], maxPoints: Int) -> String {
        guard !samples.isEmpty else { return "[]" }
        let step = max(1, samples.count / maxPoints)
        let sampled = Array(stride(from: 0, to: samples.count, by: step).map { samples[$0] }.prefix(maxPoints))
        let arr: [[String: Any]] = sampled.map { s in
            [
                "time": (s.time * 10).rounded() / 10,
                "pressure": (s.pressure * 10).rounded() / 10,
                "flow": (s.flow * 100).rounded() / 100,
                "weight": (s.weight * 10).rounded() / 10,
                "temp": (s.temp * 10).rounded() / 10
            ]
        }
        return String(data: (try? JSONSerialization.data(withJSONObject: arr)) ?? Data(), encoding: .utf8) ?? "[]"
    }

    private func systemPrompt(app: AppModel) -> String {
        """
        你是 OpenDATA App 内置的温豆季 DATA-S AI 助手（角色类似 OpenHOYI 的 HOYI.AI，但只面向 DATA-S）。
        通过工具按需读取真实机器数据，不要编造未读到的参数、锅炉温度或历史曲线。
        机器事实：DATA-S 通过 BLE GATT 服务 …1910、Modbus …2B10、FF55 事件 …2C10 通讯；曲线采用原生压力优先或流量优先定时阶段（秒整数 + 阶段后浸泡等待秒整数），不是手冲分段注水。压力单位 bar（编码 ×10），流量目标编码 ml/s×10，实时流量寄存器 1422 为原始 mL/s，冲泡温度 1409 ×0.1°C。当前固件 \(app.machine.firmwareVersion.map(String.init) ?? "未读取")，工作曲线编码格式 \(app.machine.effectiveFormat.label)，机器当前状态 \(app.machine.runStatus.label)。
        安全铁律：
        1. 你可以读取机器状态、曲线库、历史与采样曲线，可以调用 propose_profile 生成曲线提案。
        2. propose_profile 只会进入 App 的「待确认提案」区；保存到曲线库、下发到机器、绑定快捷键和启动/停止萃取都必须由用户在 App 原生界面确认。绝不能向用户声称已经写入或启动机器。
        3. 用户对曲线满意时，明确引导用户点提案卡上的「保存到曲线库」或「下发并确认」。
        4. 回答中文、专业、直接，引用具体 bar / ml/s / 秒 / °C 数值；当流量优先与压力优先差异明显时解释粉饼阻力与泵水特性。
        5. 当前选中曲线「\(app.selectedProfile.name)」；历史记录共 \(app.shots.count) 杯；当前自动闭环状态：\(app.closedLoop.statusMessage)。
        """
    }
}
