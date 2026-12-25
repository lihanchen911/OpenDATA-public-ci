import Foundation

public enum AIProtocolKind: String, Codable, Sendable, CaseIterable {
    case openAI = "openai"
    case anthropic = "anthropic"

    public init(rawString: String) {
        self = rawString.lowercased().contains("anthropic") ? .anthropic : .openAI
    }

    public var title: String {
        switch self {
        case .openAI: return "OpenAI 兼容 (/chat/completions)"
        case .anthropic: return "Anthropic Claude (/v1/messages)"
        }
    }
}

public struct AIProviderPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let shortTitle: String
    public let baseURL: String
    public let model: String
    public let models: [String]
    public let protocolKind: AIProtocolKind
    public let keyPlaceholder: String
    public let helpURL: String
    public let note: String

    public init(id: String, title: String, shortTitle: String, baseURL: String, model: String,
                models: [String], protocolKind: AIProtocolKind, keyPlaceholder: String,
                helpURL: String, note: String) {
        self.id = id
        self.title = title
        self.shortTitle = shortTitle
        self.baseURL = baseURL
        self.model = model
        self.models = models
        self.protocolKind = protocolKind
        self.keyPlaceholder = keyPlaceholder
        self.helpURL = helpURL
        self.note = note
    }
}

public enum AIProviderCatalog {
    public static let defaultProviderID = "deepseek"

    public static let presets: [AIProviderPreset] = [
        AIProviderPreset(
            id: "deepseek", title: "DeepSeek", shortTitle: "DeepSeek",
            baseURL: "https://api.deepseek.com", model: "deepseek-chat",
            models: ["deepseek-chat", "deepseek-reasoner"],
            protocolKind: .openAI, keyPlaceholder: "输入 DeepSeek API Key（sk-...）",
            helpURL: "https://platform.deepseek.com/api_keys",
            note: "DeepSeek 官方接口；deepseek-chat 适合工具调用对话，deepseek-reasoner 偏深度推理。"
        ),
        AIProviderPreset(
            id: "doubao", title: "豆包（火山方舟）", shortTitle: "豆包",
            baseURL: "https://ark.cn-beijing.volces.com/api/v3", model: "doubao-seed-1-6-250615",
            models: ["doubao-seed-1-6-250615", "doubao-seed-1-6-flash-250828", "doubao-pro-32k-241215"],
            protocolKind: .openAI, keyPlaceholder: "输入火山方舟 API Key",
            helpURL: "https://console.volcengine.com/ark/region:ark+cn-beijing/apiKey",
            note: "模型框可直接填火山方舟模型 ID，或控制台创建的推理接入点 ID（ep-xxxxxxxx）。"
        ),
        AIProviderPreset(
            id: "moonshot", title: "Kimi（月之暗面）", shortTitle: "Kimi",
            baseURL: "https://api.moonshot.cn/v1", model: "kimi-k2-0905-preview",
            models: ["kimi-k2-0905-preview", "kimi-latest", "moonshot-v1-8k", "moonshot-v1-32k"],
            protocolKind: .openAI, keyPlaceholder: "输入 Kimi / Moonshot API Key（sk-...）",
            helpURL: "https://platform.moonshot.cn/console/api-keys",
            note: "Moonshot 官方 OpenAI 兼容接口，支持工具调用模型。"
        ),
        AIProviderPreset(
            id: "zhipu", title: "智谱 GLM", shortTitle: "智谱 GLM",
            baseURL: "https://open.bigmodel.cn/api/paas/v4", model: "glm-4.6",
            models: ["glm-4.6", "glm-4.5", "glm-4.5-air"],
            protocolKind: .openAI, keyPlaceholder: "输入智谱开放平台 API Key",
            helpURL: "https://bigmodel.cn/usercenter/proj-mgmt/apikeys",
            note: "智谱 BigModel 官方 OpenAI 兼容 v4 接口。"
        ),
        AIProviderPreset(
            id: "qwen", title: "通义千问（阿里云）", shortTitle: "通义千问",
            baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1", model: "qwen-plus",
            models: ["qwen-plus", "qwen-max", "qwen-turbo"],
            protocolKind: .openAI, keyPlaceholder: "输入阿里云百炼 API Key（sk-...）",
            helpURL: "https://bailian.console.aliyun.com/?apiKey=1",
            note: "阿里云百炼 DashScope 的 OpenAI 兼容模式入口。"
        ),
        AIProviderPreset(
            id: "openai", title: "OpenAI", shortTitle: "OpenAI",
            baseURL: "https://api.openai.com/v1", model: "gpt-4.1",
            models: ["gpt-4.1", "gpt-4.1-mini", "gpt-4o", "gpt-4o-mini"],
            protocolKind: .openAI, keyPlaceholder: "输入 OpenAI API Key（sk-...）",
            helpURL: "https://platform.openai.com/api-keys",
            note: "OpenAI 官方 Chat Completions 接口；也可在自定义中填 Azure / 中转网关地址。"
        ),
        AIProviderPreset(
            id: "anthropic", title: "Claude（Anthropic）", shortTitle: "Claude",
            baseURL: "https://api.anthropic.com", model: "claude-sonnet-4-20250514",
            models: ["claude-sonnet-4-20250514", "claude-3-7-sonnet-latest", "claude-3-5-haiku-latest"],
            protocolKind: .anthropic, keyPlaceholder: "输入 Anthropic API Key（sk-ant-...）",
            helpURL: "https://console.anthropic.com/settings/keys",
            note: "走 Anthropic 原生 Messages 协议（x-api-key + anthropic-version），自动转换工具调用。"
        ),
        AIProviderPreset(
            id: "gemini", title: "Gemini（Google）", shortTitle: "Gemini",
            baseURL: "https://generativelanguage.googleapis.com/v1beta/openai", model: "gemini-2.5-flash",
            models: ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"],
            protocolKind: .openAI, keyPlaceholder: "输入 Google AI Studio API Key（AIza...）",
            helpURL: "https://aistudio.google.com/app/apikey",
            note: "使用 Google 官方 OpenAI 兼容端点（v1beta/openai/chat/completions）。"
        ),
        AIProviderPreset(
            id: "siliconflow", title: "硅基流动 SiliconFlow", shortTitle: "硅基流动",
            baseURL: "https://api.siliconflow.cn/v1", model: "deepseek-ai/DeepSeek-V3",
            models: ["deepseek-ai/DeepSeek-V3", "Qwen/Qwen2.5-72B-Instruct", "Qwen/Qwen2.5-32B-Instruct"],
            protocolKind: .openAI, keyPlaceholder: "输入 SiliconFlow API Key（sk-...）",
            helpURL: "https://cloud.siliconflow.cn/account/ak",
            note: "聚合多模型的 OpenAI 兼容接口，模型名需带机构前缀（如 deepseek-ai/...）。"
        ),
        AIProviderPreset(
            id: "custom", title: "自定义接口", shortTitle: "自定义",
            baseURL: "", model: "",
            models: [],
            protocolKind: .openAI, keyPlaceholder: "输入自定义接口的 API Key",
            helpURL: "",
            note: "可填任意 OpenAI 兼容地址（OneAPI/NewAPI/Ollama 请带 /v1）或 Anthropic /v1/messages 地址。"
        )
    ]

    public static func preset(for id: String) -> AIProviderPreset {
        presets.first(where: { $0.id == id }) ?? presets[0]
    }

    public static func isValidProviderID(_ id: String) -> Bool {
        presets.contains(where: { $0.id == id })
    }
}

public struct AIEndpointConfig: Codable, Equatable, Sendable {
    public var baseURL: String
    public var model: String
    public var protocolKind: String

    public init(baseURL: String, model: String, protocolKind: String = "openai") {
        self.baseURL = baseURL
        self.model = model
        self.protocolKind = protocolKind
    }

    public static func fromPreset(_ p: AIProviderPreset) -> AIEndpointConfig {
        AIEndpointConfig(baseURL: p.baseURL, model: p.model, protocolKind: p.protocolKind.rawValue)
    }
}

public enum AITransportError: Error, LocalizedError {
    case invalidURL(String)
    case invalidPayload(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let s): return "API 地址无效：\(s)"
        case .invalidPayload(let s): return s
        }
    }
}

public enum AITransportCodec {
    // MARK: URL resolution
    public static func endpointURLString(baseURL: String, kind: AIProtocolKind) -> String? {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard !base.isEmpty else { return nil }
        switch kind {
        case .openAI:
            if !base.hasSuffix("/chat/completions") { base += "/chat/completions" }
        case .anthropic:
            if base.hasSuffix("/v1/messages") {
                // already complete
            } else if base.hasSuffix("/messages") {
                // allow custom full messages endpoint
            } else if base.hasSuffix("/v1") {
                base += "/messages"
            } else {
                base += "/v1/messages"
            }
        }
        guard let u = URL(string: base), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https", u.host != nil else {
            return nil
        }
        return base
    }

    // MARK: Anthropic pure request/response conversion (operates on OpenAI-shaped message dictionaries)
    public static func anthropicToolDefinitions(from openAITools: [[String: Any]]) -> [[String: Any]] {
        var out: [[String: Any]] = []
        for t in openAITools {
            if let fn = t["function"] as? [String: Any], let name = fn["name"] as? String {
                out.append([
                    "name": name,
                    "description": fn["description"] as? String ?? "",
                    "input_schema": fn["parameters"] as? [String: Any] ?? ["type": "object", "properties": [:]]
                ])
            } else if let name = t["name"] as? String, t["input_schema"] != nil {
                _ = name
                out.append(t)
            }
        }
        return out
    }

    public static func plainText(from content: Any?) -> String {
        if let s = content as? String { return s }
        if let arr = content as? [[String: Any]] {
            let parts = arr.compactMap { b -> String? in
                if (b["type"] as? String) == "text" { return b["text"] as? String }
                return b["text"] as? String
            }
            return parts.joined(separator: "\n")
        }
        return ""
    }

    public static func anthropicMessageParts(from openAIMessages: [[String: Any]]) -> (system: String, messages: [[String: Any]]) {
        var systemParts: [String] = []
        var raw: [[String: Any]] = []

        for m in openAIMessages {
            let role = m["role"] as? String ?? "user"
            if role == "system" {
                let s = plainText(from: m["content"])
                if !s.isEmpty { systemParts.append(s) }
                continue
            }
            if role == "tool" {
                let tr: [String: Any] = [
                    "type": "tool_result",
                    "tool_use_id": m["tool_call_id"] as? String ?? "",
                    "content": plainText(from: m["content"])
                ]
                if !raw.isEmpty, raw[raw.count - 1]["role"] as? String == "user",
                   var blocks = raw[raw.count - 1]["content"] as? [[String: Any]],
                   blocks.first?["type"] as? String == "tool_result" {
                    blocks.append(tr)
                    raw[raw.count - 1]["content"] = blocks
                } else {
                    raw.append(["role": "user", "content": [tr]])
                }
                continue
            }
            if role == "assistant" {
                var blocks: [[String: Any]] = []
                let text = plainText(from: m["content"])
                if !text.isEmpty { blocks.append(["type": "text", "text": text]) }
                if let calls = m["tool_calls"] as? [[String: Any]] {
                    for c in calls {
                        let fn = c["function"] as? [String: Any] ?? [:]
                        var inputObj: [String: Any] = [:]
                        if let s = fn["arguments"] as? String, let d = s.data(using: .utf8),
                           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                            inputObj = obj
                        } else if let obj = fn["arguments"] as? [String: Any] {
                            inputObj = obj
                        }
                        blocks.append([
                            "type": "tool_use",
                            "id": c["id"] as? String ?? UUID().uuidString,
                            "name": fn["name"] as? String ?? "",
                            "input": inputObj
                        ])
                    }
                }
                if blocks.isEmpty { blocks.append(["type": "text", "text": "…"]) }
                raw.append(["role": "assistant", "content": blocks])
                continue
            }
            // user or unknown role -> user
            let text = plainText(from: m["content"])
            raw.append(["role": "user", "content": text.isEmpty ? " " : text])
        }

        // Merge consecutive messages with identical roles so Anthropic role-alternation invariant always holds.
        var merged: [[String: Any]] = []
        for m in raw {
            let r = m["role"] as? String ?? "user"
            if !merged.isEmpty, merged[merged.count - 1]["role"] as? String == r {
                let prevC = toContentBlocks(merged[merged.count - 1]["content"])
                let curC = toContentBlocks(m["content"])
                merged[merged.count - 1]["content"] = prevC + curC
            } else {
                merged.append(m)
            }
        }
        if merged.first?["role"] as? String == "assistant" {
            merged.insert(["role": "user", "content": "（继续）"], at: 0)
        }
        return (systemParts.joined(separator: "\n\n"), merged)
    }

    private static func toContentBlocks(_ content: Any?) -> [[String: Any]] {
        if let arr = content as? [[String: Any]] { return arr }
        let s = plainText(from: content)
        return [["type": "text", "text": s.isEmpty ? " " : s]]
    }

    public static func buildAnthropicBody(model: String, messages: [[String: Any]], tools: [[String: Any]]?,
                                          jsonMode: Bool, includeTemperature: Bool) -> [String: Any] {
        let parts = anthropicMessageParts(from: messages)
        var system = parts.system
        if jsonMode {
            let jsonHint = "Important: output ONLY a single valid JSON object. Do not wrap it in Markdown code fences and do not add any prose before or after it."
            system = system.isEmpty ? jsonHint : (system + "\n\n" + jsonHint)
        }
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "messages": parts.messages
        ]
        if !system.isEmpty { body["system"] = system }
        if let tools, !tools.isEmpty {
            body["tools"] = anthropicToolDefinitions(from: tools)
        }
        if includeTemperature { body["temperature"] = 0.3 }
        return body
    }

    /// Parses Anthropic Messages response into (assistantText, OpenAI-shaped toolCalls array).
    public static func parseAnthropicResponse(_ data: Data) throws -> (text: String, toolCalls: [[String: Any]]) {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw AITransportError.invalidPayload("Anthropic 响应不是合法 JSON")
        }
        if let err = root["error"] as? [String: Any] {
            let msg = err["message"] as? String ?? "未知错误"
            throw AITransportError.invalidPayload("Anthropic 返回错误：\(msg)")
        }
        guard let blocks = root["content"] as? [[String: Any]] else {
            throw AITransportError.invalidPayload(String(data: data, encoding: .utf8)?.prefix(300).description ?? "缺少 content 字段")
        }
        var texts: [String] = []
        var calls: [[String: Any]] = []
        for b in blocks {
            let type = b["type"] as? String ?? ""
            if type == "text", let t = b["text"] as? String {
                texts.append(t)
            } else if type == "tool_use" {
                let input = b["input"] as? [String: Any] ?? [:]
                let argData = (try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys])) ?? Data("{}".utf8)
                let argStr = String(data: argData, encoding: .utf8) ?? "{}"
                calls.append([
                    "id": b["id"] as? String ?? UUID().uuidString,
                    "type": "function",
                    "function": [
                        "name": b["name"] as? String ?? "",
                        "arguments": argStr
                    ]
                ])
            }
        }
        return (texts.joined(separator: "\n"), calls)
    }

    // MARK: Error & parameter negotiation helpers (multi-provider 400 fallback)
    public static func extractErrorMessage(_ data: Data) -> String? {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String { return msg }
        if let msg = obj["message"] as? String { return msg }
        if let err = obj["error"] as? String { return err }
        return nil
    }

    public static func shouldDropResponseFormat(status: Int, message: String) -> Bool {
        guard status == 400 else { return false }
        let l = message.lowercased()
        return l.contains("response_format") || l.contains("json_object") || l.contains("json_schema") || l.contains("response format")
    }

    public static func shouldDropTemperature(status: Int, message: String) -> Bool {
        guard status == 400 else { return false }
        return message.lowercased().contains("temperature")
    }

    public static func shouldDropToolChoice(status: Int, message: String) -> Bool {
        guard status == 400 else { return false }
        return message.lowercased().contains("tool_choice")
    }

    /// Extracts the first balanced {...} JSON object substring (tolerates surrounding prose / ```json fences).
    public static func extractJSONObjectString(from text: String) -> String? {
        let cleaned = text.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "")
        guard let first = cleaned.firstIndex(of: "{"), let last = cleaned.lastIndex(of: "}"), first <= last else {
            return nil
        }
        return String(cleaned[first...last])
    }
}
