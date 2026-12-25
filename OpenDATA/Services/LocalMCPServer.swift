import OpenDATACore
import Foundation
import Network
import Darwin
import Security

@MainActor
final class LocalMCPServer: ObservableObject {
    @Published var isRunning = false
    @Published var endpointText = ""
    @Published var statusText = "Open MCP 已关闭"
    @Published var token: String = ""
    @Published var requestsServed = 0
    @Published var lastClientSummary = ""

    private var listener: NWListener?
    private var connections: [UUID: NWConnection] = [:]
    private var buffers: [UUID: Data] = [:]
    private var ports: Int = 18765

    var callTool: ((String, [String: Any]) async -> String)?
    var toolsProvider: (() -> [[String: Any]])?

    init() {
        if let saved = KeychainStore.read("openmcp.token"), !saved.isEmpty {
            token = saved
        } else {
            let generated = Self.generateToken()
            KeychainStore.save(generated, account: "openmcp.token")
            token = generated
        }
    }

    static func generateToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    func regenerateToken() {
        token = Self.generateToken()
        KeychainStore.save(token, account: "openmcp.token")
        statusText = isRunning ? "令牌已更换，请同步更新外部 AI 客户端" : statusText
    }

    func start(port: Int) {
        stop()
        guard port >= 1024, port <= 65535 else { statusText = "端口范围需 1024–65535"; return }
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else { statusText = "端口无效"; return }
        ports = port
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let l: NWListener
        do { l = try NWListener(using: params, on: nwPort) } catch {
            statusText = "启动 MCP 监听失败：\(error.localizedDescription)"
            return
        }
        listener = l
        l.service = NWListener.Service(name: "OpenDATA", type: "_openmcp._tcp")
        l.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                switch state {
                case .ready:
                    self.isRunning = true
                    let ip = Self.localWiFiIP() ?? "本机局域网IP"
                    self.endpointText = "http://\(ip):\(port)/mcp"
                    self.statusText = "Open MCP 运行中（仅 Wi-Fi 局域网，已启用 Bearer 令牌验证）"
                case .failed(let err):
                    self.isRunning = false
                    self.statusText = "监听失败：\(err.localizedDescription)"
                case .cancelled:
                    self.isRunning = false
                default: break
                }
            }
        }
        l.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in self?.accept(connection) }
        }
        l.start(queue: DispatchQueue.main)
    }

    func stop() {
        for (_, c) in connections { c.cancel() }
        connections.removeAll()
        buffers.removeAll()
        listener?.cancel()
        listener = nil
        isRunning = false
        endpointText = ""
        statusText = "Open MCP 已关闭"
    }

    private func accept(_ connection: NWConnection) {
        let id = UUID()
        connections[id] = connection
        buffers[id] = Data()
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                Task { @MainActor in self?.removeConnection(id) }
            default: break
            }
        }
        connection.start(queue: DispatchQueue.main)
        receiveNext(connection: connection, id: id)
    }

    private func receiveNext(connection: NWConnection, id: UUID) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            Task { @MainActor in
                guard self.connections[id] != nil else { return }
                if let data, !data.isEmpty {
                    self.buffers[id, default: Data()].append(data)
                    if self.buffers[id]?.count ?? 0 > 2_000_000 {
                        self.sendAndClose(connection: connection, id: id, status: 413, text: "Payload Too Large", data: Data())
                        return
                    }
                    if self.tryProcessHTTPBuffer(id: id) { return }
                }
                if isComplete || error != nil {
                    self.removeConnection(id)
                } else {
                    self.receiveNext(connection: connection, id: id)
                }
            }
        }
    }

    private func tryProcessHTTPBuffer(id: UUID) -> Bool {
        guard let conn = connections[id], var buffer = buffers[id] else { return false }
        let separator = Data([13, 10, 13, 10])
        guard let range = buffer.range(of: separator) else { return false }
        let headerData = buffer.subdata(in: 0..<range.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            sendAndClose(connection: conn, id: id, status: 400, text: "Bad Request", data: Data()); return true
        }
        let lines = headerText.components(separatedBy: "\r\n")
        let firstParts = (lines.first ?? "").split(separator: " ").map(String.init)
        guard firstParts.count >= 2 else {
            sendAndClose(connection: conn, id: id, status: 400, text: "Bad Request", data: Data()); return true
        }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let k = line[..<colon].lowercased().trimmingCharacters(in: .whitespaces)
                let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
            }
        }
        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = range.upperBound
        let expectedTotal = bodyStart + max(0, contentLength)
        guard buffer.count >= expectedTotal else { return false }
        let body = contentLength > 0 ? buffer.subdata(in: bodyStart..<expectedTotal) : Data()
        if buffer.count > expectedTotal { buffer = buffer.subdata(in: expectedTotal..<buffer.count) } else { buffer = Data() }
        buffers[id] = buffer
        processRequest(method: firstParts[0].uppercased(), path: firstParts[1], headers: headers, body: body, connection: conn, id: id)
        return true
    }

    private func removeConnection(_ id: UUID) {
        if let c = connections.removeValue(forKey: id) { c.cancel() }
        buffers[id] = nil
    }

    private func processRequest(method: String, path: String, headers: [String: String], body: Data,
                                connection: NWConnection, id: UUID) {
        let conn = connection
        requestsServed += 1
        lastClientSummary = "\(method) \(path) · \(DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium))"

        if method == "GET" && path.hasPrefix("/health") {
            sendJSON(connection: conn, id: id, status: 200, object: .object(["status": .string("ok"), "server": .string("OpenDATA")]))
            return
        }
        guard let auth = headers["authorization"], auth == "Bearer \(token)" else {
            sendJSON(connection: conn, id: id, status: 401, object: .object(["error": .string("Unauthorized：请提供正确的 Bearer token")]))
            return
        }

        if method == "DELETE" {
            sendAndClose(connection: conn, id: id, status: 200, text: "OK", data: Data())
            return
        }
        guard method == "POST" else {
            sendAndClose(connection: conn, id: id, status: 405, text: "Method Not Allowed", data: Data())
            return
        }
        guard let request = try? MCPProtocolCodec.parse(body) else {
            sendJSONData(connection: conn, id: id, status: 400, data: MCPProtocolCodec.error(id: .null, code: -32700, message: "Parse error"))
            return
        }

        if request.isNotification {
            // MCP Streamable HTTP 通知用 202 空响应确认。
            sendAndClose(connection: conn, id: id, status: 202, text: "Accepted", data: Data())
            return
        }

        switch request.method {
        case "initialize":
            sendJSONData(connection: conn, id: id, status: 200, data: MCPProtocolCodec.success(id: request.id ?? .null, result: MCPProtocolCodec.initializeResult()), sessionHeader: UUID().uuidString)
        case "ping":
            sendJSONData(connection: conn, id: id, status: 200, data: MCPProtocolCodec.success(id: request.id ?? .null, result: .object([:])))
        case "tools/list":
            let toolValues: [JSONValue]
            if let provider = toolsProvider {
                var parsed: [JSONValue] = []
                for dict in provider() {
                    if let data = try? JSONSerialization.data(withJSONObject: dict), let v = try? JSONValue.parse(data) {
                        parsed.append(v)
                    }
                }
                toolValues = parsed
            } else {
                if case .array(let arr) = OpenDATAITools.toolSummaryJSON() { toolValues = arr } else { toolValues = [] }
            }
            sendJSONData(connection: conn, id: id, status: 200, data: MCPProtocolCodec.success(id: request.id ?? .null, result: .object(["tools": .array(toolValues)])))
        case "tools/call":
            let params = request.params
            let name = params["name"]?.stringValue ?? ""
            let allowedNames = toolsProvider?().compactMap { $0["name"] as? String }
            if allowedNames == nil && !OpenDATAITools.specs.contains(where: { $0.name == name }) {
                sendJSONData(connection: conn, id: id, status: 200, data: MCPProtocolCodec.success(id: request.id ?? .null, result: MCPProtocolCodec.toolResult(.object(["error": .string("未知工具 \(name)")]), isError: true)))
                return
            }
            var argsDict: [String: Any] = [:]
            if let a = params["arguments"], let data = try? a.data(), let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                argsDict = obj
            }
            Task { [weak self] in
                guard let self else { return }
                let output: String
                if let handler = self.callTool { output = await handler(name, argsDict) }
                else { output = "{\"error\":\"工具执行器未就绪\"}" }
                let value = (try? JSONValue.parse(Data(output.utf8))) ?? .string(output)
                let rpc = MCPProtocolCodec.success(id: request.id ?? .null, result: MCPProtocolCodec.toolResult(value))
                await MainActor.run { self.sendJSONData(connection: conn, id: id, status: 200, data: rpc) }
            }
        default:
            sendJSONData(connection: conn, id: id, status: 200, data: MCPProtocolCodec.error(id: request.id ?? .null, code: -32601, message: "Method not found"))
        }
    }

    private func sendJSON(connection: NWConnection, id: UUID, status: Int, object: JSONValue) {
        sendJSONData(connection: connection, id: id, status: status, data: (try? object.data()) ?? Data())
    }

    private func sendJSONData(connection: NWConnection, id: UUID, status: Int, data: Data, sessionHeader: String? = nil) {
        let head = "HTTP/1.1 \(status) \(reasonPhrase(status))\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(data.count)\r\nConnection: close\r\nMcp-Session-Id: \(sessionHeader ?? UUID().uuidString)\r\n\r\n"
        var packet = Data(head.utf8)
        packet.append(data)
        connection.send(content: packet, completion: .contentProcessed { [weak self] _ in
            Task { @MainActor in self?.removeConnection(id) }
        })
    }

    private func sendAndClose(connection: NWConnection, id: UUID, status: Int, text: String, data: Data) {
        let head = "HTTP/1.1 \(status) \(text)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(data.count)\r\nConnection: close\r\nMcp-Session-Id: \(UUID().uuidString)\r\n\r\n"
        var packet = Data(head.utf8)
        packet.append(data)
        connection.send(content: packet, completion: .contentProcessed { [weak self] _ in
            Task { @MainActor in self?.removeConnection(id) }
        })
    }

    private func reasonPhrase(_ code: Int) -> String {
        switch code {
        case 200: return "OK"
        case 202: return "Accepted"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 405: return "Method Not Allowed"
        case 413: return "Payload Too Large"
        default: return "Error"
        }
    }

    private static func localWiFiIP() -> String? {
        var address: String?
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0 else { return nil }
        defer { freeifaddrs(interfaces) }
        var current = interfaces
        while let ptr = current {
            let interface = ptr.pointee
            let family = Int32(interface.ifa_addr.pointee.sa_family)
            if family == AF_INET {
                let name = String(cString: interface.ifa_name)
                if name == "en0" || name.hasPrefix("en") {
                    var addr = interface.ifa_addr.pointee
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(&addr, socklen_t(MemoryLayout<sockaddr_in>.size), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let s = String(cString: host)
                        if !s.hasPrefix("169.254") { address = s; if name == "en0" { break } }
                    }
                }
            }
            current = interface.ifa_next
        }
        return address
    }
}
