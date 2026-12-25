import Foundation

public struct ToolSpec: Sendable {
    public let name: String
    public let description: String
    public let parameters: JSONValue
    public let requiresNativeConfirmation: Bool

    public init(name: String, description: String, parameters: JSONValue, requiresNativeConfirmation: Bool = false) {
        self.name = name
        self.description = description
        self.parameters = parameters
        self.requiresNativeConfirmation = requiresNativeConfirmation
    }

    public var openAIFunctionJSON: JSONValue {
        .object([
            "type": .string("function"),
            "function": .object([
                "name": .string(name),
                "description": .string(description),
                "parameters": parameters
            ])
        ])
    }
}

public enum OpenDATAITools {
    public static let specs: [ToolSpec] = [
        ToolSpec(name: "get_machine_status",
                 description: "读取温豆季 DATA-S 当前连接状态、运行状态、冲泡/蒸汽锅炉温度与设定、压力、流量、累计水量、秤重、固件版本与曲线编码格式、报警码。只读。",
                 parameters: .object(["type": .string("object"), "properties": .object([:])])),
        ToolSpec(name: "list_profiles",
                 description: "列出本机曲线库中的配方（ID、名称、烘焙标签、目标水温、目标液重/水量、段数与阶段概要）。只读。",
                 parameters: .object(["type": .string("object"), "properties": .object([:])])),
        ToolSpec(name: "get_profile_detail",
                 description: "读取指定 ID 或当前选中曲线的完整阶段参数。",
                 parameters: .object([
                    "type": .string("object"),
                    "properties": .object(["id": .object(["type": .string("string"), "description": .string("曲线 UUID；省略则取当前选中曲线")])])
                 ])),
        ToolSpec(name: "get_shot_history",
                 description: "读取最近若干杯萃取摘要（液重、粉量、粉水比、时长、峰值/平均压力、口味标签与评分），用于复盘对比。",
                 parameters: .object([
                    "type": .string("object"),
                    "properties": .object(["limit": .object(["type": .string("integer"), "description": .string("返回杯数，默认 5，最大 20")])])
                 ])),
        ToolSpec(name: "get_shot_curve",
                 description: "读取某杯（默认最近一杯）的采样曲线，返回降采样后的时间、压力、流量、液重、温度序列。",
                 parameters: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "id": .object(["type": .string("string"), "description": .string("记录 UUID，省略取最近一杯")]),
                        "maxPoints": .object(["type": .string("integer"), "description": .string("最多返回点数，默认 60")])
                    ])
                 ])),
        ToolSpec(name: "propose_profile",
                 description: "提交一条 DATA-S 变压或变流曲线提案。只会进入 App 的待确认提案区，必须由用户在原生界面确认后才会保存到曲线库或下发到机器；绝不能声称已经写入机器。",
                 parameters: .object([
                    "type": .string("object"),
                    "required": .array([.string("name"), .string("brewTempC"), .string("finishKind"), .string("finishValue"), .string("stages")]),
                    "properties": .object([
                        "name": .object(["type": .string("string")]),
                        "roastTag": .object(["type": .string("string")]),
                        "brewTempC": .object(["type": .string("integer"), "minimum": .number(85), "maximum": .number(98)]),
                        "finishKind": .object(["type": .string("string"), "enum": .array([.string("weight"), .string("volume")])]),
                        "finishValue": .object(["type": .string("number")]),
                        "autoLink": .object(["type": .string("boolean")]),
                        "reason": .object(["type": .string("string")]),
                        "grindAdvice": .object(["type": .string("string")]),
                        "stages": .object([
                            "type": .string("array"),
                            "minItems": .number(1),
                            "maxItems": .number(12),
                            "items": .object([
                                "type": .string("object"),
                                "required": .array([.string("label"), .string("duration"), .string("priority")]),
                                "properties": .object([
                                    "label": .object(["type": .string("string")]),
                                    "duration": .object(["type": .string("integer"), "minimum": .number(1), "maximum": .number(120)]),
                                    "priority": .object(["type": .string("string"), "enum": .array([.string("pressure"), .string("flow")])]),
                                    "pressure": .object(["type": .string("number"), "minimum": .number(0), "maximum": .number(12)]),
                                    "flow": .object(["type": .string("number"), "minimum": .number(0), "maximum": .number(12)]),
                                    "waitAfter": .object(["type": .string("integer"), "minimum": .number(0), "maximum": .number(120)])
                                ])
                            ])
                        ])
                    ])
                 ]), requiresNativeConfirmation: true),
        ToolSpec(name: "get_closed_loop_status",
                 description: "读取自动闭环调参当前是否武装、级别、当前候选曲线、门禁检查清单和阶段状态。只读。",
                 parameters: .object(["type": .string("object"), "properties": .object([:])]))
    ]

    public static var openAIToolArray: [JSONValue] { specs.map { $0.openAIFunctionJSON } }

    public static func toolSummaryJSON() -> JSONValue {
        .array(specs.map { spec in
            .object([
                "name": .string(spec.name),
                "description": .string(spec.description),
                "inputSchema": spec.parameters
            ])
        })
    }
}

public struct MCPRequest: Sendable {
    public let id: JSONValue?
    public let method: String
    public let params: JSONValue
    public var isNotification: Bool { id == nil || id == .null }
}

public enum MCPProtocolCodec {
    public static let protocolVersion = "2025-03-26"

    public static func parse(_ data: Data) throws -> MCPRequest {
        let value = try JSONValue.parse(data)
        guard let obj = value.objectValue, let method = obj["method"]?.stringValue else {
            throw ModbusProtocolError.invalidArgument("JSON-RPC 请求缺少 method")
        }
        return MCPRequest(id: obj["id"], method: method, params: obj["params"] ?? .object([:]))
    }

    public static func initializeResult() -> JSONValue {
        .object([
            "protocolVersion": .string(protocolVersion),
            "capabilities": .object(["tools": .object([:])]),
            "serverInfo": .object(["name": .string("OpenDATA for DATA-S"), "version": .string("0.1.0")])
        ])
    }

    public static func success(id: JSONValue, result: JSONValue) -> Data {
        let obj = JSONValue.object(["jsonrpc": .string("2.0"), "id": id, "result": result])
        return (try? obj.data()) ?? Data()
    }

    public static func error(id: JSONValue, code: Int, message: String) -> Data {
        let obj = JSONValue.object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "error": .object(["code": .number(Double(code)), "message": .string(message)])
        ])
        return (try? obj.data()) ?? Data()
    }

    public static func toolResult(_ value: JSONValue, isError: Bool = false) -> JSONValue {
        .object([
            "content": .array([.object(["type": .string("text"), "text": .string(value.jsonString(pretty: true))])]),
            "isError": .bool(isError)
        ])
    }
}
