import XCTest
@testable import OpenDATACore

final class AIProviderTests: XCTestCase {

    func testCatalogWellFormed() {
        let ids = AIProviderCatalog.presets.map { $0.id }
        XCTAssertEqual(Set(ids).count, ids.count, "Provider IDs must be unique")
        XCTAssertGreaterThanOrEqual(ids.count, 10)
        for p in AIProviderCatalog.presets where p.id != "custom" {
            XCTAssertFalse(p.baseURL.isEmpty, p.id)
            XCTAssertFalse(p.model.isEmpty, p.id)
            XCTAssertTrue(p.models.contains(p.model), "\(p.id) models list should include default model")
            XCTAssertFalse(p.keyPlaceholder.isEmpty)
        }
        XCTAssertTrue(AIProviderCatalog.isValidProviderID("custom"))
        XCTAssertFalse(AIProviderCatalog.isValidProviderID("nonexistent"))
        XCTAssertEqual(AIProviderCatalog.preset(for: "nonexistent").id, "deepseek")
    }

    func testOpenAIEndpointResolution() {
        XCTAssertEqual(AITransportCodec.endpointURLString(baseURL: "https://api.deepseek.com", kind: .openAI),
                       "https://api.deepseek.com/chat/completions")
        XCTAssertEqual(AITransportCodec.endpointURLString(baseURL: "https://api.deepseek.com/", kind: .openAI),
                       "https://api.deepseek.com/chat/completions")
        XCTAssertEqual(AITransportCodec.endpointURLString(baseURL: " https://ark.cn-beijing.volces.com/api/v3 ", kind: .openAI),
                       "https://ark.cn-beijing.volces.com/api/v3/chat/completions")
        XCTAssertEqual(AITransportCodec.endpointURLString(baseURL: "https://api.moonshot.cn/v1/chat/completions", kind: .openAI),
                       "https://api.moonshot.cn/v1/chat/completions")
        XCTAssertNil(AITransportCodec.endpointURLString(baseURL: "", kind: .openAI))
        XCTAssertNil(AITransportCodec.endpointURLString(baseURL: "ftp://example.com", kind: .openAI))
    }

    func testAnthropicEndpointResolution() {
        let expected = "https://api.anthropic.com/v1/messages"
        XCTAssertEqual(AITransportCodec.endpointURLString(baseURL: "https://api.anthropic.com", kind: .anthropic), expected)
        XCTAssertEqual(AITransportCodec.endpointURLString(baseURL: "https://api.anthropic.com/", kind: .anthropic), expected)
        XCTAssertEqual(AITransportCodec.endpointURLString(baseURL: "https://api.anthropic.com/v1", kind: .anthropic), expected)
        XCTAssertEqual(AITransportCodec.endpointURLString(baseURL: "https://api.anthropic.com/v1/messages", kind: .anthropic), expected)
    }

    func testAnthropicToolsConversion() {
        let tools: [[String: Any]] = [
            [
                "type": "function",
                "function": [
                    "name": "machine_context",
                    "description": "读取机器状态",
                    "parameters": ["type": "object", "properties": [String: Any]()]
                ]
            ]
        ]
        let converted = AITransportCodec.anthropicToolDefinitions(from: tools)
        XCTAssertEqual(converted.count, 1)
        XCTAssertEqual(converted[0]["name"] as? String, "machine_context")
        XCTAssertEqual(converted[0]["description"] as? String, "读取机器状态")
        XCTAssertNotNil(converted[0]["input_schema"])
        XCTAssertNil(converted[0]["function"])
        XCTAssertTrue(JSONSerialization.isValidJSONObject(converted))
    }

    func testAnthropicMessagePartsToolGroupingAndAlternation() {
        let messages: [[String: Any]] = [
            ["role": "system", "content": "你是 DATA.AI"],
            ["role": "user", "content": "看看机器"],
            ["role": "assistant", "content": "", "tool_calls": [
                ["id": "call_1", "type": "function", "function": ["name": "machine_context", "arguments": "{\"a\":1}"]],
                ["id": "call_2", "type": "function", "function": ["name": "list_curves", "arguments": "{}"]]
            ]],
            ["role": "tool", "tool_call_id": "call_1", "content": "{\"ok\":true}"],
            ["role": "tool", "tool_call_id": "call_2", "content": "[]"]
        ]
        let parts = AITransportCodec.anthropicMessageParts(from: messages)
        XCTAssertEqual(parts.system, "你是 DATA.AI")
        XCTAssertEqual(parts.messages.count, 3)
        XCTAssertEqual(parts.messages[0]["role"] as? String, "user")
        XCTAssertEqual(parts.messages[1]["role"] as? String, "assistant")
        let aBlocks = parts.messages[1]["content"] as? [[String: Any]] ?? []
        XCTAssertEqual(aBlocks.filter { ($0["type"] as? String) == "tool_use" }.count, 2)
        // Two consecutive tool messages must merge into ONE user message containing two tool_result blocks
        XCTAssertEqual(parts.messages[2]["role"] as? String, "user")
        let tBlocks = parts.messages[2]["content"] as? [[String: Any]] ?? []
        XCTAssertEqual(tBlocks.count, 2)
        XCTAssertEqual(tBlocks[0]["type"] as? String, "tool_result")
        XCTAssertEqual(tBlocks[1]["tool_use_id"] as? String, "call_2")
        XCTAssertTrue(JSONSerialization.isValidJSONObject(parts.messages))

        // Consecutive user messages merge to satisfy role alternation
        let consec = AITransportCodec.anthropicMessageParts(from: [
            ["role": "user", "content": "第一句"],
            ["role": "user", "content": "第二句"]
        ])
        XCTAssertEqual(consec.messages.count, 1)
    }

    func testBuildAnthropicBodyAndTemperatureToggle() {
        let body = AITransportCodec.buildAnthropicBody(
            model: "claude-test",
            messages: [["role": "system", "content": "sys"], ["role": "user", "content": "hi"]],
            tools: nil, jsonMode: true, includeTemperature: false
        )
        XCTAssertEqual(body["model"] as? String, "claude-test")
        XCTAssertEqual(body["max_tokens"] as? Int, 4096)
        XCTAssertNil(body["temperature"])
        let sys = body["system"] as? String ?? ""
        XCTAssertTrue(sys.contains("sys") && sys.contains("JSON"))
        XCTAssertTrue(JSONSerialization.isValidJSONObject(body))

        let body2 = AITransportCodec.buildAnthropicBody(
            model: "claude-test",
            messages: [["role": "user", "content": "hi"]],
            tools: nil, jsonMode: false, includeTemperature: true
        )
        XCTAssertEqual(body2["temperature"] as? Double, 0.3)
    }

    func testParseAnthropicResponseTextAndToolUse() throws {
        let payload: [String: Any] = [
            "id": "msg_123", "type": "message", "role": "assistant", "stop_reason": "tool_use",
            "content": [
                ["type": "text", "text": "先查一下机器状态。"],
                ["type": "tool_use", "id": "toolu_01", "name": "machine_context", "input": ["detail": true, "topN": 3]]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let parsed = try AITransportCodec.parseAnthropicResponse(data)
        XCTAssertEqual(parsed.text, "先查一下机器状态。")
        XCTAssertEqual(parsed.toolCalls.count, 1)
        let c0 = parsed.toolCalls[0]
        XCTAssertEqual(c0["id"] as? String, "toolu_01")
        let fn = c0["function"] as? [String: Any]
        XCTAssertEqual(fn?["name"] as? String, "machine_context")
        let argsStr = fn?["arguments"] as? String ?? ""
        let argsObj = try JSONSerialization.jsonObject(with: Data(argsStr.utf8)) as? [String: Any]
        XCTAssertEqual(argsObj?["detail"] as? Bool, true)
        XCTAssertEqual((argsObj?["topN"] as? NSNumber)?.intValue, 3)

        // Round-trip back into Anthropic history produces matching tool_use blocks
        let followUp = AITransportCodec.anthropicMessageParts(from: [
            ["role": "user", "content": "开始"],
            ["role": "assistant", "content": parsed.text, "tool_calls": parsed.toolCalls],
            ["role": "tool", "tool_call_id": "toolu_01", "content": "{\"ready\":true}"]
        ])
        let aContent = followUp.messages[1]["content"] as? [[String: Any]] ?? []
        let tu = aContent.first { ($0["type"] as? String) == "tool_use" }
        XCTAssertEqual(tu?["id"] as? String, "toolu_01")
        let input = tu?["input"] as? [String: Any]
        XCTAssertEqual(input?["detail"] as? Bool, true)
    }

    func testFallbackPredicatesAndJSONExtraction() {
        XCTAssertTrue(AITransportCodec.shouldDropResponseFormat(status: 400, message: "Unsupported parameter: response_format"))
        XCTAssertFalse(AITransportCodec.shouldDropResponseFormat(status: 401, message: "response_format"))
        XCTAssertTrue(AITransportCodec.shouldDropTemperature(status: 400, message: "temperature is not supported for this model"))
        XCTAssertFalse(AITransportCodec.shouldDropTemperature(status: 400, message: "model not found"))
        XCTAssertTrue(AITransportCodec.shouldDropToolChoice(status: 400, message: "tool_choice is invalid"))

        let fenced = "好的，曲线如下：\n```json\n{\"name\":\"测试\",\"stages\":[]}\n```\n请确认"
        XCTAssertEqual(AITransportCodec.extractJSONObjectString(from: fenced), "{\"name\":\"测试\",\"stages\":[]}")
        XCTAssertNil(AITransportCodec.extractJSONObjectString(from: "没有 JSON"))
    }
}
