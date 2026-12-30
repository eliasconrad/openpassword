import Foundation
import Network

struct AgentHTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
}

struct AgentHTTPResponse {
    let status: Int
    let headers: [String: String]
    let body: Data

    static func json(status: Int, object: Any) -> AgentHTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return AgentHTTPResponse(status: status, headers: ["Content-Type": "application/json; charset=utf-8"], body: data)
    }
}

final class AgentServer: @unchecked Sendable {
    typealias Handler = @Sendable (AgentHTTPRequest) async -> AgentHTTPResponse

    private let port: UInt16
    private let handler: Handler
    private let queue = DispatchQueue(label: "eu.eliasconrad.openpassword.agent")
    private var listener: NWListener?
    var onStateChange: ((Bool, String?) -> Void)?

    init(port: UInt16, handler: @escaping Handler) {
        self.port = port
        self.handler = handler
    }

    func start() throws {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw NSError(domain: "OpenPassword", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid port"])
        }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: nwPort)
        parameters.allowLocalEndpointReuse = true
        let newListener = try NWListener(using: parameters)
        newListener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.onStateChange?(true, nil)
            case .failed(let error):
                self?.onStateChange?(false, error.localizedDescription)
            case .waiting(let error):
                self?.onStateChange?(false, error.localizedDescription)
            default:
                break
            }
        }
        newListener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener = newListener
        newListener.start(queue: queue)
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ connection: NWConnection) {
        let reader = AgentConnectionReader(connection: connection, queue: queue, handler: handler)
        reader.start()
    }
}

final class AgentConnectionReader {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let handler: AgentServer.Handler
    private var buffer = Data()
    private var finished = false

    init(connection: NWConnection, queue: DispatchQueue, handler: @escaping AgentServer.Handler) {
        self.connection = connection
        self.queue = queue
        self.handler = handler
    }

    func start() {
        connection.start(queue: queue)
        receive()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [self] data, _, isComplete, error in
            if let data, !data.isEmpty {
                buffer.append(data)
            }
            if Self.hasInvalidLength(buffer) {
                finished = true
                Self.send(AgentHTTPResponse.json(status: 400, object: ["error": "Invalid Content-Length"]), on: connection)
                return
            }
            if let request = Self.parse(buffer) {
                finished = true
                Task { [self] in
                    let response = await handler(request)
                    Self.send(response, on: connection)
                }
                return
            }
            if error != nil || isComplete || buffer.count > 262_144 || finished {
                connection.cancel()
                return
            }
            receive()
        }
    }

    static let maxBodyBytes = 262_144

    /// Content-Length must be a plain non-negative integer no larger than the body cap.
    static func contentLength(_ raw: String?) -> Int? {
        guard let raw else { return 0 }
        guard !raw.isEmpty, raw.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(raw), value <= maxBodyBytes else { return nil }
        return value
    }

    static func hasInvalidLength(_ data: Data) -> Bool {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)),
              let text = String(data: data.subdata(in: data.startIndex..<headerEnd.lowerBound), encoding: .utf8) else { return false }
        for line in text.components(separatedBy: "\r\n").dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            if line[..<colon].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" {
                return contentLength(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)) == nil
            }
        }
        return false
    }

    static func parse(_ data: Data) -> AgentHTTPRequest? {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headerData = data.subdata(in: data.startIndex..<headerEnd.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let first = lines.first else { return nil }
        let parts = first.split(separator: " ", maxSplits: 2).map(String.init)
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }
        guard let contentLength = Self.contentLength(headers["content-length"]) else { return nil }
        let bodyStart = headerEnd.upperBound
        let available = data.distance(from: bodyStart, to: data.endIndex)
        if available < contentLength { return nil }
        let bodyEnd = data.index(bodyStart, offsetBy: contentLength)
        let body = Data(data[bodyStart..<bodyEnd])
        let path = parts[1].components(separatedBy: "?").first ?? parts[1]
        return AgentHTTPRequest(method: parts[0].uppercased(), path: path, headers: headers, body: body)
    }

    private static func send(_ response: AgentHTTPResponse, on connection: NWConnection) {
        let reason = statusText(response.status)
        var headers = response.headers
        let contentType = headers.removeValue(forKey: "Content-Type") ?? "application/json; charset=utf-8"
        var head = "HTTP/1.1 \(response.status) \(reason)\r\n"
        head += "Content-Type: \(contentType)\r\n"
        head += "Content-Length: \(response.body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n"
        for (key, value) in headers {
            head += "\(key): \(value)\r\n"
        }
        head += "\r\n"
        var output = Data(head.utf8)
        output.append(response.body)
        connection.send(content: output, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func statusText(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 202: return "Accepted"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 409: return "Conflict"
        case 410: return "Gone"
        case 413: return "Payload Too Large"
        case 429: return "Too Many Requests"
        case 500: return "Internal Server Error"
        case 503: return "Service Unavailable"
        default: return "OK"
        }
    }
}
