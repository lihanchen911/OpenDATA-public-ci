import Foundation
import OpenDATACore

enum DeepSeekError: LocalizedError {
    case missingKey
    case invalidURL
    case http(Int, String)
    case badPayload(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .missingKey: return "尚未填写当前服务商的 API Key（请在「设置 → AI 助手」选择服务商并保存 Key）"
        case .invalidURL: return "API 地址格式不正确（请检查 Base URL，自定义 OpenAI 兼容地址通常以 /v1 或版本段结尾）"
        case .http(let code, let msg): return "AI 接口返回 HTTP \(code)：\(msg)"
        case .badPayload(let s): return "AI 响应解析失败：\(s)"
        case .cancelled: return "AI 请求已取消"
        }
    }
}

enum OpenAICompatibleClient {
    static func chat(apiKey: String, baseURL: String, model: String,
                     protocolKind: String = "openai",
                     initialMessages: [[String: Any]],
                     tools: [[String: Any]]? = nil,
                     jsonMode: Bool = false,
                     timeout: TimeInterval = 60,
                     toolExecutor: ((String, [String: Any], String) async -> String)? = nil) async throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw DeepSeekError.missingKey }
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty else {
            throw DeepSeekError.badPayload("模型名称不能为空：请在设置里选择常用模型或手动填写模型 ID。")
        }
        let kind = AIProtocolKind(rawString: protocolKind)
        guard let urlString = AITransportCodec.endpointURLString(baseURL: baseURL, kind: kind),
              let url = URL(string: urlString) else {
            throw DeepSeekError.invalidURL
        }

        var messages = initialMessages
        let apiTools: [[String: Any]]? = tools

        // Once the target model rejects an optional OpenAI param, remember it for subsequent tool rounds.
        var allowJSONFormat = true
        var includeTemperature = true
        var includeToolChoice = true

        for _ in 0..<12 {
            try Task.checkCancellation()

            let data: Data = try await sendWithNegotiation(
                url: url, apiKey: key, model: trimmedModel, kind: kind, messages: messages,
                tools: apiTools, jsonMode: jsonMode, timeout: timeout,
                allowJSONFormat: &allowJSONFormat, includeTemperature: &includeTemperature,
                includeToolChoice: &includeToolChoice
            )

            let content: String
            let toolCalls: [[String: Any]]

            switch kind {
            case .openAI:
                guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let choices = root["choices"] as? [[String: Any]],
                      let first = choices.first,
                      let message = first["message"] as? [String: Any] else {
                    throw DeepSeekError.badPayload(String(data: data, encoding: .utf8)?.prefix(300).description ?? "")
                }
                content = AITransportCodec.plainText(from: message["content"])
                toolCalls = message["tool_calls"] as? [[String: Any]] ?? []
            case .anthropic:
                do {
                    let parsed = try AITransportCodec.parseAnthropicResponse(data)
                    content = parsed.text
                    toolCalls = parsed.toolCalls
                } catch let e as AITransportError {
                    throw DeepSeekError.badPayload(e.localizedDescription)
                } catch {
                    throw DeepSeekError.badPayload(error.localizedDescription)
                }
            }

            if !toolCalls.isEmpty, let executor = toolExecutor {
                messages.append([
                    "role": "assistant",
                    "content": content,
                    "tool_calls": toolCalls
                ])
                await dispatchToolCalls(toolCalls, messages: &messages, executor: executor)
                continue
            }
            return content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "模型未返回文本，请重试。" : content
        }
        throw DeepSeekError.badPayload("工具调用轮次超过 12 次仍未结束，已中止保护")
    }

    private static func sendWithNegotiation(
        url: URL, apiKey: String, model: String, kind: AIProtocolKind, messages: [[String: Any]],
        tools: [[String: Any]]?, jsonMode: Bool, timeout: TimeInterval,
        allowJSONFormat: inout Bool, includeTemperature: inout Bool, includeToolChoice: inout Bool
    ) async throws -> Data {
        var adjustments = 0
        while true {
            try Task.checkCancellation()
            var request = URLRequest(url: url, timeoutInterval: timeout)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")

            let body: [String: Any]
            switch kind {
            case .openAI:
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                var b: [String: Any] = ["model": model, "messages": messages]
                if includeTemperature { b["temperature"] = 0.3 }
                if let t = tools, !t.isEmpty {
                    b["tools"] = t
                    if includeToolChoice { b["tool_choice"] = "auto" }
                }
                if jsonMode && allowJSONFormat { b["response_format"] = ["type": "json_object"] }
                body = b
            case .anthropic:
                request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
                request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
                body = AITransportCodec.buildAnthropicBody(
                    model: model, messages: messages, tools: tools,
                    jsonMode: jsonMode, includeTemperature: includeTemperature
                )
            }

            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            if (200..<300).contains(status) { return data }

            let msg = AITransportCodec.extractErrorMessage(data) ?? String(data: data, encoding: .utf8) ?? "未知错误"

            if adjustments < 5 {
                if kind == .openAI, jsonMode, allowJSONFormat,
                   AITransportCodec.shouldDropResponseFormat(status: status, message: msg) {
                    allowJSONFormat = false
                    adjustments += 1
                    continue
                }
                if includeTemperature, AITransportCodec.shouldDropTemperature(status: status, message: msg) {
                    includeTemperature = false
                    adjustments += 1
                    continue
                }
                if kind == .openAI, includeToolChoice,
                   AITransportCodec.shouldDropToolChoice(status: status, message: msg) {
                    includeToolChoice = false
                    adjustments += 1
                    continue
                }
            }
            throw DeepSeekError.http(status, String(msg.prefix(400)))
        }
    }

    private static func dispatchToolCalls(
        _ toolCalls: [[String: Any]], messages: inout [[String: Any]],
        executor: (String, [String: Any], String) async -> String
    ) async {
        for call in toolCalls {
            let id = call["id"] as? String ?? UUID().uuidString
            let fn = call["function"] as? [String: Any] ?? [:]
            let name = fn["name"] as? String ?? ""
            let rawArgs: String
            if let s = fn["arguments"] as? String { rawArgs = s.isEmpty ? "{}" : s }
            else if let obj = fn["arguments"] as? [String: Any],
                    let d = try? JSONSerialization.data(withJSONObject: obj) {
                rawArgs = String(data: d, encoding: .utf8) ?? "{}"
            } else { rawArgs = "{}" }
            let argsDict = ((try? JSONSerialization.jsonObject(with: Data(rawArgs.utf8))) as? [String: Any]) ?? [:]
            let result = await executor(name, argsDict, rawArgs)
            messages.append([
                "role": "tool",
                "tool_call_id": id,
                "content": result.isEmpty ? "{}" : result
            ])
        }
    }

    static func functionTools() -> [[String: Any]] {
        guard let data = try? OpenDATAIToolsBridge.data(),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr
    }

    private static func extractErrorMessage(_ data: Data) -> String? {
        AITransportCodec.extractErrorMessage(data)
    }
}

enum OpenDATAIToolsBridge {
    static func data() throws -> Data {
        let arr = JSONValue.array(OpenDATAITools.openAIToolArray)
        return try arr.data()
    }
}
