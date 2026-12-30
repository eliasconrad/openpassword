import Foundation

// OpenPassword CLI helper.
// Reads a lease's secrets from the local OpenPassword app and injects them into a child process.

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func usage() -> Never {
    print("""
    openpassword - command line helper for OpenPassword agent leases

    Usage:
      openpassword run --lease <lease-id> --token <lease-token> -- <command> [args...]

    The secrets from an approved lease are injected as environment variables into the
    child process only. They are never printed.

    Environment:
      OPENPASSWORD_BASE_URL   Base URL of the local app (default http://127.0.0.1:47820)
    """)
    exit(0)
}

let arguments = CommandLine.arguments
if arguments.count < 2 || arguments.contains("--help") || arguments.contains("-h") {
    usage()
}

guard arguments[1] == "run" else {
    fail("Unknown command: \(arguments[1])\nRun openpassword --help for usage.")
}

var leaseID = ""
var leaseToken = ""
var command: [String] = []
var index = 2
while index < arguments.count {
    let arg = arguments[index]
    if arg == "--" {
        command = Array(arguments[(index + 1)...])
        break
    }
    switch arg {
    case "--lease":
        index += 1
        if index < arguments.count { leaseID = arguments[index] }
    case "--token":
        index += 1
        if index < arguments.count { leaseToken = arguments[index] }
    default:
        fail("Unknown option: \(arg)")
    }
    index += 1
}

guard !leaseID.isEmpty, !leaseToken.isEmpty, !command.isEmpty else {
    fail("Usage: openpassword run --lease <lease-id> --token <lease-token> -- <command> [args...]")
}
guard UUID(uuidString: leaseID) != nil else {
    fail("Invalid lease id.")
}

let base = (ProcessInfo.processInfo.environment["OPENPASSWORD_BASE_URL"] ?? "http://127.0.0.1:47820").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
guard let url = URL(string: "\(base)/leases/\(leaseID)/env"), let host = url.host, host == "127.0.0.1" || host == "localhost" else {
    fail("OPENPASSWORD_BASE_URL must point to the local OpenPassword app.")
}
guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
    fail("Invalid OPENPASSWORD_BASE_URL.")
}

var request = URLRequest(url: url)
request.httpMethod = "POST"
request.timeoutInterval = 30
request.setValue("Bearer \(leaseToken)", forHTTPHeaderField: "Authorization")
request.setValue("openpassword-cli", forHTTPHeaderField: "User-Agent")

let semaphore = DispatchSemaphore(value: 0)
var responseData: Data?
var statusCode = 0
var requestError: String?
URLSession(configuration: .ephemeral).dataTask(with: request) { data, response, error in
    requestError = error?.localizedDescription
    responseData = data
    statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
    semaphore.signal()
}.resume()
semaphore.wait()

if let requestError {
    fail("Could not reach OpenPassword. Is the app running and unlocked? (\(requestError))")
}
guard statusCode == 200, let data = responseData,
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let env = object["env"] as? [String: String] else {
    var message = "Lease request failed (HTTP \(statusCode))."
    if let data = responseData, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let detail = object["error"] as? String {
        message = detail
    }
    fail(message)
}

var environment = ProcessInfo.processInfo.environment
for (key, value) in env { environment[key] = value }
environment["OPENPASSWORD_LEASE_ID"] = leaseID

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
process.arguments = command
process.environment = environment
process.standardInput = FileHandle.standardInput
process.standardOutput = FileHandle.standardOutput
process.standardError = FileHandle.standardError

// Forward termination signals to the child.
var signalSources: [DispatchSourceSignal] = []
for signalNumber in [SIGINT, SIGTERM] {
    signal(signalNumber, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
    source.setEventHandler {
        if process.isRunning { process.terminate() }
    }
    source.resume()
    signalSources.append(source)
}

do {
    try process.run()
} catch {
    fail("Could not start command: \(error.localizedDescription)")
}
process.waitUntilExit()
exit(process.terminationStatus)
