// StreamableHTTPTransport — Optional zero-dependency localhost Streamable HTTP MCP transport via Network.
// INVARIANT: Binds loopback (127.0.0.1) by default; caps request bodies at 1 MiB; zero third-party deps.
// WHY: Allows local/Tailscale HTTP MCP clients to talk to Telegraph without adding SwiftNIO or Vapor.

import Foundation
import Network

public final class StreamableHTTPTransport: @unchecked Sendable {
    private static let maxRequestBytes = 1_048_576

    private let server: TelegraphMCPServer
    private let host: String
    private let port: UInt16
    private let queue = DispatchQueue(label: "studio.bulkhead.telegraph.http")
    private var listener: NWListener?

    public init(server: TelegraphMCPServer, host: String = "127.0.0.1", port: UInt16 = 8787) {
        self.server = server
        self.host = host
        self.port = port
    }

    public func start() throws {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw TelegraphError.invalidArguments("Invalid TCP port: \(port)")
        }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: nwPort)

        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] connection in
            self?.handleConnection(connection)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTP(on: connection, buffer: Data())
    }

    private func receiveHTTP(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data {
                accumulated.append(data)
            }
            if accumulated.count > Self.maxRequestBytes {
                self.sendResponse(connection, status: "413 Payload Too Large", body: Data("{\"error\":\"payload too large\"}".utf8))
                return
            }

            if let parsed = Self.parseHTTPRequest(accumulated) {
                Task {
                    await self.route(parsed, on: connection)
                }
                return
            }

            if isComplete {
                connection.cancel()
                return
            }
            self.receiveHTTP(on: connection, buffer: accumulated)
        }
    }

    private func route(_ req: ParsedHTTPRequest, on connection: NWConnection) async {
        if req.method == "GET" && req.path == "/health" {
            let body = Data("{\"ok\":true,\"server\":\"telegraph-mcp\",\"version\":\"\(TelegraphMCPServer.serverVersion)\"}".utf8)
            sendResponse(connection, status: "200 OK", body: body)
            return
        }

        if req.method == "POST" && (req.path == "/mcp" || req.path == "/") {
            if let responseData = await server.handleJSONData(req.body) {
                sendResponse(connection, status: "200 OK", body: responseData)
            } else {
                sendResponse(connection, status: "202 Accepted", body: Data())
            }
            return
        }

        sendResponse(connection, status: "404 Not Found", body: Data("{\"error\":\"not found\"}".utf8))
    }

    private func sendResponse(_ connection: NWConnection, status: String, body: Data) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var wire = Data(header.utf8)
        wire.append(body)
        connection.send(content: wire, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private struct ParsedHTTPRequest {
        let method: String
        let path: String
        let body: Data
    }

    private static func parseHTTPRequest(_ data: Data) -> ParsedHTTPRequest? {
        let separator = Data("\r\n\r\n".utf8)
        guard let range = data.range(of: separator) else { return nil }
        guard let headerText = String(data: data[..<range.lowerBound], encoding: .utf8) else { return nil }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }

        var contentLength = 0
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                if key == "content-length" {
                    let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    contentLength = Int(val) ?? 0
                }
            }
        }

        let bodyStart = range.upperBound
        let available = data.count - bodyStart
        guard available >= contentLength else { return nil }
        let body = data[bodyStart..<(bodyStart + contentLength)]
        return ParsedHTTPRequest(method: String(parts[0]), path: String(parts[1]), body: Data(body))
    }
}
