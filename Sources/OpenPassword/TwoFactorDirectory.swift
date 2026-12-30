import Foundation

/// Sites that offer two-factor authentication, from 2fa.directory (MIT), bundled as
/// `Web/assets/twofactor.json` and refreshed with `Scripts/update_2fa_directory.py`.
/// Lookups are local: no site name leaves this Mac.
enum TwoFactorDirectory {
    struct Site: Equatable {
        let domain: String
        let methods: [String]
        let documentation: String
        var offersOneTimeCodes: Bool { methods.contains("totp") }
    }

    private static let sites: [String: (methods: [String], doc: String)] = {
        guard let url = Bundle.module.url(forResource: "twofactor", withExtension: "json", subdirectory: "Web/assets"),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = root["sites"] as? [String: [Any]] else { return [:] }
        var result: [String: (methods: [String], doc: String)] = [:]
        result.reserveCapacity(raw.count)
        for (domain, entry) in raw {
            guard entry.count == 2, let methods = entry[0] as? [String], let doc = entry[1] as? String else { continue }
            result[domain] = (methods, doc)
        }
        return result
    }()

    static var count: Int { sites.count }

    /// The site entry for a host: the host itself, then its parent domains (never a public
    /// suffix), so www.github.com finds github.com.
    static func site(forHost rawHost: String) -> Site? {
        var host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        while host.contains(".") {
            if let entry = sites[host] { return Site(domain: host, methods: entry.methods, documentation: entry.doc) }
            guard let dot = host.firstIndex(of: ".") else { break }
            host = String(host[host.index(after: dot)...])
            if BrowserDomain.isPublicSuffix(host) { break }
        }
        return nil
    }

    /// The first saved URL of a login whose site offers one-time codes.
    static func oneTimeCodeSite(for item: Item) -> Site? {
        for raw in item.urls {
            guard let host = BrowserDomain.parseItemURL(raw)?.host, let site = site(forHost: host), site.offersOneTimeCodes else { continue }
            return site
        }
        return nil
    }
}
