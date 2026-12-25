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
        case .missingKey: return "尚未填写 DeepSeek API Key（请在设备页设置中保存）"
        case .invalidURL: return "API 地址格式不正确"
        case .http(let code, let msg): return "AI 接口返回 HTTP \(code)：\(msg)"
        case .badPayload(let s): return "AI 响应解析失败：\(s)"
        case .cancelled: return "AI 请求已取消"
        }
    }
}

enum OpenAICompatibleClient {
    private static func endpointURL(_ baseURL: String) throws -> URL {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if !base.hasSuffix("/chat/completions") { base += "/chat/completions" }
        guard let url = URL(string: base), url.scheme?.hasPrefix("http") == true else { throw DeepSeekError.invalidURL }
        return url
    }

    static func chat(apiKey: String, baseURL: String, model: String,
                     initialMessages: [[String: Any]],
                     tools: [[String: Any]]? = nil,
                     jsonMode: Bool = false,
                     timeout: TimeInterval = 60,
                     toolExecutor: ((String, [String: Any], String) async -> String)? = nil) async throws -> String {
        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw DeepSeekError.missingKey }
        let url = try endpointURL(baseURL)
        var messages = initialMessages
        let apiTools: [[String: Any]]? = tools

        for _ in 0..<12 {
            try Task.checkCancellation()
            var body: [String: Any] = [
                "model": model,
                "messages": messages,
                "temperature": 0.3
            ]
            if let t = apiTools, !t.isEmpty {
                body["tools"] = t
                body["tool_choice"] = "auto"
            }
            if jsonMode { body["response_format"] = ["type": "json_object"] }

            let payload = try JSONSerialization.data(withJSONObject: body, options: [])
            var request = URLRequest(url: url, timeoutInterval: timeout)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.httpBody = payload

            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard (200..<300).contains(status) else {
                // 某些中转网关不支持 json_object，退回普通提示词 JSON。
                if jsonMode && status == 400 {
                    return try await chat(apiKey: apiKey, baseURL: baseURL, model: model,
                                          initialMessages: initialMessages, tools: nil,
                                          jsonMode: false, timeout: timeout, toolExecutor: nil)
                }
                let msg = extractErrorMessage(data) ?? String(data: data, encoding: .utf8) ?? "未知错误"
                throw DeepSeekError.http(status, String(msg.prefix(400)))
            }

            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = root["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let message = first["message"] as? [String: Any] else {
                throw DeepSeekError.badPayload(String(data: data, encoding: .utf8)?.prefix(300).description ?? "")
            }

            let content = message["content"] as? String ?? ""
            let toolCalls = message["tool_calls"] as? [[String: Any]] ?? []
            if !toolCalls.isEmpty, let executor = toolExecutor {
                messages.append([
                    "role": "assistant",
                    "content": content.isEmpty ? NSNull() : content,
                    "tool_calls": toolCalls
                ])
                for call in toolCalls {
                    let id = call["id"] as? String ?? UUID().uuidString
                    let fn = call["function"] as? [String: Any] ?? [:]
                    let name = fn["name"] as? String ?? ""
                    let rawArgs: String
                    if let s = fn["arguments"] as? String { rawArgs = s }
                    else if let obj = fn["arguments"] as? [String: Any],
                            let d = try? JSONSerialization.data(withJSONObject: obj) {
                        rawArgs = String(data: d, encoding: .utf8) ?? "{}"
                    } else { rawArgs = "{}" }
                    let argsDict = ((try? JSONSerialization.jsonObject(with: Data(rawArgs.utf8))) as? [String: Any]) ?? [:]
                    let toolResult = await executor(name, argsDict, rawArgs)
                    messages.append(["role": "tool", "tool_call_id": id, "content": toolResult])
                }
                continue
            }
            return content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "模型未返回文本，请重试。" : content
        }
        throw DeepSeekError.badPayload("工具调用轮次超过 12 次仍未结束，已中止保护")
    }

    static func functionTools() -> [[String: Any]] {
        guard let data = try? OpenDATAIToolsBridge.data(),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr
    }

    private static func extractErrorMessage(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String { return msg }
        if let msg = obj["message"] as? String { return msg }
        return nil
    }
}

enum OpenDATAIToolsBridge {
    static func data() throws -> Data {
        let arr = JSONValue.array(OpenDATAITools.openAIToolArray)
        return try arr.data()
    }
}
