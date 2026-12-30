import Foundation

// OpenPassword MCP stdio bridge.
// Reads newline-delimited JSON-RPC 2.0 from stdin and forwards it to the local
// OpenPassword app over loopback HTTP. Keeps the bearer token out of client config
// history by reading it from OPENPASSWORD_TOKEN or --token.

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let arguments = CommandLine.arguments
var token = ProcessInfo.processInfo.environment["OPENPASSWORD_TOKEN"] ?? ""
var endpoint = ProcessInfo.processInfo.environment["OPENPASSWORD_URL"] ?? "http://127.0.0.1:47820/mcp"

var index = 1
while index < arguments.count {
    switch arguments[index] {
    case "--token":
        index += 1
        if index < arguments.count { token = arguments[index] }
    case "--url":
        index += 1
        if index < arguments.count { endpoint = arguments[index] }
    case "--help", "-h":
        print("""
        openpassword-mcp - stdio MCP bridge for OpenPassword

        Environment:
          OPENPASSWORD_TOKEN   Agent token created in OpenPassword (required)
          OPENPASSWORD_URL     MCP endpoint (default http://127.0.0.1:47820/mcp)

        Example MCP client configuration:
          {
            "mcpServers": {
              "openpassword": {
                "command": "openpassword-mcp",
                "env": { "OPENPASSWORD_TOKEN": "op_..." }
              }
            }
          }
        """)
        exit(0)
    default:
        break
    }
    index += 1
}

guard !token.isEmpty else {
    fail("openpassword-mcp: set OPENPASSWORD_TOKEN to an agent token created in OpenPassword (Settings > Agent access).")
}
guard let url = URL(string: endpoint), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
    fail("openpassword-mcp: invalid OPENPASSWORD_URL.")
}
guard url.host == "127.0.0.1" || url.host == "localhost" || url.host == "::1" else {
    fail("openpassword-mcp: only local loopback URLs are allowed.")
}

let session = URLSession(configuration: .ephemeral)

/// Starts OpenPassword in the menu bar without a window, like 1Password's MCP relay does.
/// Waits up to 20 seconds for the local agent server to answer /health.
func launchAppInBackground() -> Bool {
    let bundleID = ProcessInfo.processInfo.environment["OPENPASSWORD_BUNDLE_ID"] ?? "eu.eliasconrad.openpassword"
    let open = Process()
    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    var arguments = ["-g", "-b", bundleID]
    // Pass a custom vault folder through (tests and separate vaults).
    if let dataDir = ProcessInfo.processInfo.environment["OPENPASSWORD_DATA_DIR"], !dataDir.isEmpty {
        arguments += ["--env", "OPENPASSWORD_DATA_DIR=\(dataDir)"]
    }
    open.arguments = arguments + ["--args", "--background"]
    open.standardOutput = FileHandle.nullDevice
    open.standardError = FileHandle.nullDevice
    do { try open.run() } catch { return false }
    open.waitUntilExit()
    guard open.terminationStatus == 0 else { return false }
    var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    components?.path = "/health"
    guard let healthURL = components?.url else { return false }
    let deadline = Date().addingTimeInterval(20)
    while Date() < deadline {
        var probe = URLRequest(url: healthURL)
        probe.timeoutInterval = 1
        let semaphore = DispatchSemaphore(value: 0)
        var ok = false
        session.dataTask(with: probe) { _, response, _ in
            ok = (response as? HTTPURLResponse)?.statusCode == 200
            semaphore.signal()
        }.resume()
        semaphore.wait()
        if ok { return true }
        Thread.sleep(forTimeInterval: 0.5)
    }
    return false
}

var triedLaunch = false

func forward(_ line: String) {
    guard let body = line.data(using: .utf8), !body.isEmpty else { return }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.httpBody = body
    // Above the 2-minute unlock wait plus the 2-minute approval wait.
    request.timeoutInterval = 300
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("openpassword-mcp", forHTTPHeaderField: "User-Agent")

    let semaphore = DispatchSemaphore(value: 0)
    var responseData: Data?
    var statusCode = 0
    var failure: String?
    var neverDelivered = false
    let task = session.dataTask(with: request) { data, response, error in
        if let error {
            failure = error.localizedDescription
            // Only a refused connection proves the request never reached the app.
            neverDelivered = (error as? URLError)?.code == .cannotConnectToHost
        }
        responseData = data
        statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        semaphore.signal()
    }
    task.resume()
    semaphore.wait()

    if let failure {
        // Not running: start it once in the background, then retry this request.
        if neverDelivered, !triedLaunch {
            triedLaunch = true
            if launchAppInBackground() { forward(line); return }
        }
        writeError(line: line, message: "OpenPassword is not reachable. Open the app and unlock the vault. (\(failure))")
        return
    }
    if statusCode == 202 { return }
    guard let data = responseData, !data.isEmpty else { return }
    if statusCode == 200 || statusCode == 400 || statusCode == 403 || statusCode == 404 || statusCode == 410 || statusCode == 429 || statusCode == 500 || statusCode == 503 {
        if statusCode == 200 {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
            return
        }
        // HTTP error: convert to a JSON-RPC error response so the client sees a clear message.
        var message = "OpenPassword returned HTTP \(statusCode)."
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let detail = object["error"] as? String {
            message = detail
        }
        writeError(line: line, message: message)
        return
    }
    writeError(line: line, message: "Unexpected response from OpenPassword (HTTP \(statusCode)).")
}

func writeError(line: String, message: String) {
    var id: Any = NSNull()
    if let data = line.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let requestID = object["id"] {
        id = requestID
    }
    let response: [String: Any] = ["jsonrpc": "2.0", "id": id, "error": ["code": -32000, "message": message]]
    if let data = try? JSONSerialization.data(withJSONObject: response, options: [.sortedKeys, .withoutEscapingSlashes]) {
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data("\n".utf8))
    }
}

while let line = readLine(strippingNewline: true) {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { continue }
    forward(trimmed)
}
