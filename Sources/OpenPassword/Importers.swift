import Foundation

struct ImportDraft {
    var type: ItemType = .login
    var title: String = ""
    var username: String = ""
    var password: String = ""
    var urls: [String] = []
    var notes: String = ""
    var totpSecret: String = ""
    var tags: [String] = []
    var apiKeySecret: String = ""
    var apiKeyID: String = ""
    var apiBaseURL: String = ""
    var environment: String = ""
}

enum ImportError: LocalizedError {
    case unsupported(String)
    case tooLarge
    case unreadable(String)
    case empty

    var errorDescription: String? {
        switch self {
        case .unsupported(let name): return "Unsupported import file: \(name)"
        case .tooLarge: return "The file is too large to import safely."
        case .unreadable(let reason): return "Could not read the file: \(reason)"
        case .empty: return "No importable items were found in this file."
        }
    }
}

enum Importers {
    static let maxFileSize = 100 * 1024 * 1024

    static func parse(url: URL) throws -> (format: String, drafts: [ImportDraft], skipped: Int) {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        if let size = values.fileSize, size > maxFileSize { throw ImportError.tooLarge }
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "csv":
            let text = try readText(url)
            return try parseCSVFile(text)
        case "json":
            let text = try readText(url)
            return try parseJSONFile(text)
        case "1pux":
            return try parse1PUX(url: url)
        default:
            throw ImportError.unsupported(url.lastPathComponent)
        }
    }

    private static func readText(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        guard data.count <= maxFileSize else { throw ImportError.tooLarge }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) ?? String(data: data, encoding: .isoLatin1) else {
            throw ImportError.unreadable("unknown text encoding")
        }
        if text.contains("\u{0}") { throw ImportError.unreadable("binary content") }
        return text
    }

    // MARK: - CSV

    static func parseCSV(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if inQuotes {
                if character == "\"" {
                    if index + 1 < characters.count, characters[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"":
                    inQuotes = true
                case ",":
                    row.append(field)
                    field = ""
                case "\r":
                    break
                case "\n":
                    row.append(field)
                    field = ""
                    if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
                    row = []
                default:
                    field.append(character)
                }
            }
            index += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
        }
        return rows
    }

    private static func normalizeHeader(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "  ", with: " ")
    }

    private static func parseCSVFile(_ text: String) throws -> (String, [ImportDraft], Int) {
        let rows = parseCSV(text)
        guard rows.count >= 1 else { throw ImportError.empty }
        let headers = rows[0].map(normalizeHeader)
        func column(_ names: [String]) -> Int? {
            for name in names {
                if let index = headers.firstIndex(of: name) { return index }
            }
            return nil
        }
        let titleCol = column(["title", "name", "item name", "account", "login title"])
        let urlCol = column(["url", "website", "web site", "uri", "login uri", "login url", "urls"])
        let userCol = column(["username", "user", "login username", "login", "user name", "login user"])
        let passCol = column(["password", "login password", "pass"])
        let notesCol = column(["notes", "note", "comments", "extra", "comment"])
        let totpCol = column(["totp", "otp", "one time password", "onetime password", "otp secret", "login totp", "2fa secret", "totp secret", "one time code"])
        let tagsCol = column(["tags", "labels", "tag", "label"])
        let typeCol = column(["type", "category", "item type"])
        let apiCol = column(["api key", "api key secret", "secret key", "api secret", "secret"])
        let keyIDCol = column(["key id", "api key id", "keyid"])
        let endpointCol = column(["endpoint", "base url", "api url", "api base url", "api endpoint"])
        let envCol = column(["environment", "env"])
        guard titleCol != nil || userCol != nil || passCol != nil else {
            throw ImportError.unreadable("no recognised columns. Include title, username, or password headers.")
        }
        var drafts: [ImportDraft] = []
        var skipped = 0
        func value(_ row: [String], _ index: Int?) -> String {
            guard let index, index < row.count else { return "" }
            return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for row in rows.dropFirst() {
            var draft = ImportDraft()
            draft.title = value(row, titleCol)
            draft.username = value(row, userCol)
            draft.password = value(row, passCol)
            draft.notes = value(row, notesCol)
            draft.totpSecret = value(row, totpCol)
            draft.apiKeySecret = value(row, apiCol)
            draft.apiKeyID = value(row, keyIDCol)
            draft.apiBaseURL = value(row, endpointCol)
            draft.environment = value(row, envCol)
            let urlText = value(row, urlCol)
            if !urlText.isEmpty {
                draft.urls = urlText.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == ";" }).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            }
            let tagsText = value(row, tagsCol)
            if !tagsText.isEmpty {
                draft.tags = tagsText.split(whereSeparator: { $0 == "," || $0 == ";" }).map { String($0).trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
            }
            let typeText = value(row, typeCol).lowercased()
            if !draft.apiKeySecret.isEmpty || typeText.contains("api") {
                draft.type = .apiKey
            } else if typeText.contains("note") && draft.password.isEmpty {
                draft.type = .secureNote
            } else if draft.password.isEmpty && draft.username.isEmpty && !draft.notes.isEmpty {
                draft.type = .secureNote
            } else {
                draft.type = .login
            }
            if draft.totpSecret.lowercased().hasPrefix("otpauth://"), let parsed = TOTP.parseOTPAuth(draft.totpSecret) {
                draft.totpSecret = parsed.secret
            }
            if draft.title.isEmpty {
                draft.title = draft.username.isEmpty ? (draft.urls.first ?? draft.apiKeyID) : draft.username
            }
            guard !draft.title.isEmpty || !draft.password.isEmpty || !draft.username.isEmpty else { skipped += 1; continue }
            if draft.title.isEmpty { draft.title = "Imported item" }
            drafts.append(draft)
        }
        guard !drafts.isEmpty else { throw ImportError.empty }
        return ("CSV", drafts, skipped)
    }

    // MARK: - JSON

    private static func parseJSONFile(_ text: String) throws -> (String, [ImportDraft], Int) {
        guard let data = text.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) else {
            throw ImportError.unreadable("invalid JSON")
        }
        if let dictionary = object as? [String: Any] {
            if let items = dictionary["items"] as? [[String: Any]] {
                if dictionary["encrypted"] as? Bool == true {
                    throw ImportError.unreadable("encrypted Bitwarden exports are not supported. Export an unencrypted JSON file.")
                }
                return try parseBitwarden(items)
            }
            if let accounts = dictionary["accounts"] as? [[String: Any]] {
                return try parse1PUXAccounts(accounts)
            }
            if let items = dictionary["items"] as? [[String: Any]], dictionary["login"] != nil || dictionary["version"] != nil {
                throw ImportError.unsupported("JSON format")
            }
        }
        if let array = object as? [[String: Any]] {
            return try parseGenericJSON(array)
        }
        throw ImportError.unsupported("JSON file")
    }

    private static func parseGenericJSON(_ array: [[String: Any]]) throws -> (String, [ImportDraft], Int) {
        var drafts: [ImportDraft] = []
        var skipped = 0
        for entry in array {
            var draft = ImportDraft()
            draft.title = (entry["title"] as? String) ?? (entry["name"] as? String) ?? ""
            let rawType = (entry["type"] as? String ?? "login").lowercased()
            draft.type = ItemType(rawValue: rawType) ?? .login
            if draft.type == .creditCard || draft.type == .identity || draft.type == .sshKey { draft.type = .login }
            draft.username = (entry["username"] as? String) ?? ""
            draft.password = (entry["password"] as? String) ?? ""
            draft.notes = (entry["notes"] as? String) ?? ""
            draft.totpSecret = (entry["totpSecret"] as? String) ?? (entry["totp_secret"] as? String) ?? ""
            draft.apiKeySecret = (entry["apiKeySecret"] as? String) ?? (entry["api_key_secret"] as? String) ?? (entry["api_key"] as? String) ?? ""
            draft.apiKeyID = (entry["apiKeyID"] as? String) ?? ""
            draft.apiBaseURL = (entry["apiBaseURL"] as? String) ?? ""
            draft.environment = (entry["environment"] as? String) ?? ""
            if let urls = entry["urls"] as? [String] { draft.urls = urls }
            else if let url = entry["url"] as? String, !url.isEmpty { draft.urls = [url] }
            if let tags = entry["tags"] as? [String] { draft.tags = tags.map { $0.lowercased() } }
            if draft.title.isEmpty && draft.username.isEmpty && draft.password.isEmpty { skipped += 1; continue }
            if draft.title.isEmpty { draft.title = "Imported item" }
            drafts.append(draft)
        }
        guard !drafts.isEmpty else { throw ImportError.empty }
        return ("JSON", drafts, skipped)
    }

    private static func parseBitwarden(_ items: [[String: Any]]) throws -> (String, [ImportDraft], Int) {
        var drafts: [ImportDraft] = []
        var skipped = 0
        func text(_ dict: [String: Any], _ key: String) -> String {
            if let value = dict[key] as? String { return value }
            if let value = dict[key] as? NSNumber { return value.stringValue }
            return ""
        }
        for entry in items {
            let typeNumber = (entry["type"] as? Int) ?? Int((entry["type"] as? NSNumber)?.intValue ?? 1)
            var draft = ImportDraft()
            draft.title = text(entry, "name")
            if let notes = entry["notes"] as? String { draft.notes = notes }
            if typeNumber == 1, let login = entry["login"] as? [String: Any] {
                draft.type = .login
                draft.username = text(login, "username")
                draft.password = text(login, "password")
                draft.totpSecret = text(login, "totp")
                if draft.totpSecret.lowercased().hasPrefix("otpauth://"), let parsed = TOTP.parseOTPAuth(draft.totpSecret) {
                    draft.totpSecret = parsed.secret
                }
                if let uris = login["uris"] as? [[String: Any]] {
                    draft.urls = uris.compactMap { $0["uri"] as? String }.filter { !$0.isEmpty }
                }
            } else if typeNumber == 2 {
                draft.type = .secureNote
            } else {
                skipped += 1
                continue
            }
            guard !draft.title.isEmpty else { skipped += 1; continue }
            drafts.append(draft)
        }
        guard !drafts.isEmpty else { throw ImportError.empty }
        return ("Bitwarden JSON", drafts, skipped)
    }

    private static func parse1PUX(url: URL) throws -> (String, [ImportDraft], Int) {
        // Stream only the export.data entry to memory with a hard byte cap. Nothing is written
        // to disk, so archive symlinks and decompression bombs cannot fill the disk.
        let limit = 4 * maxFileSize
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-p", url.path, "export.data"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch {
            throw ImportError.unreadable("could not unpack the 1PUX archive")
        }
        var data = Data()
        let handle = output.fileHandleForReading
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            data.append(chunk)
            if data.count > limit {
                process.terminate()
                process.waitUntilExit()
                throw ImportError.tooLarge
            }
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0, !data.isEmpty else {
            throw ImportError.unreadable("export.data is missing from the archive")
        }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accounts = root["accounts"] as? [[String: Any]] else {
            throw ImportError.unreadable("export.data is not a valid 1PUX archive")
        }
        return try parse1PUXAccounts(accounts)
    }

    private static func parse1PUXAccounts(_ accounts: [[String: Any]]) throws -> (String, [ImportDraft], Int) {
        var drafts: [ImportDraft] = []
        var skipped = 0
        for account in accounts {
            guard let vaults = account["vaults"] as? [[String: Any]] else { continue }
            for vault in vaults {
                guard let items = vault["items"] as? [[String: Any]] else { continue }
                for entry in items {
                    guard let overview = entry["overview"] as? [String: Any] else { skipped += 1; continue }
                    let title = (overview["title"] as? String) ?? ""
                    let url = (overview["url"] as? String) ?? ""
                    let tags = (overview["tags"] as? [String]) ?? []
                    var fields: [(designation: String, name: String, value: String)] = []
                    if let details = entry["details"] as? [String: Any], let rawFields = details["fields"] as? [[String: Any]] {
                        for field in rawFields {
                            let designation = ((field["designation"] as? String) ?? "").lowercased()
                            let name = (field["name"] as? String) ?? ""
                            let value: String
                            if let string = field["value"] as? String { value = string }
                            else if let number = field["value"] as? NSNumber { value = number.stringValue }
                            else { value = "" }
                            if !value.isEmpty { fields.append((designation, name, value)) }
                        }
                    }
                    func first(_ designation: String) -> String {
                        fields.first(where: { $0.designation == designation })?.value ?? ""
                    }
                    var draft = ImportDraft()
                    draft.title = title
                    draft.tags = tags.map { $0.lowercased() }
                    draft.username = first("username")
                    draft.password = first("password")
                    draft.notes = first("notesplain")
                    draft.totpSecret = fields.first(where: { $0.designation.contains("totp") || $0.name.lowercased().contains("one-time") || $0.name.lowercased().contains("totp") })?.value ?? ""
                    if draft.totpSecret.lowercased().hasPrefix("otpauth://"), let parsed = TOTP.parseOTPAuth(draft.totpSecret) {
                        draft.totpSecret = parsed.secret
                    }
                    var urls: [String] = []
                    if !url.isEmpty { urls.append(url) }
                    for field in fields where field.designation == "url" && !urls.contains(field.value) { urls.append(field.value) }
                    draft.urls = urls
                    draft.type = draft.password.isEmpty ? (draft.username.isEmpty ? .secureNote : .login) : .login
                    if draft.title.isEmpty && draft.username.isEmpty && draft.password.isEmpty { skipped += 1; continue }
                    if draft.title.isEmpty { draft.title = draft.urls.first ?? "Imported item" }
                    drafts.append(draft)
                }
            }
        }
        guard !drafts.isEmpty else { throw ImportError.empty }
        return ("1Password 1PUX", drafts, skipped)
    }
}
