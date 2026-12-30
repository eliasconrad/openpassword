import AppKit
import Foundation

/// Finds AI agents on this Mac (desktop apps and command-line tools that speak MCP) and
/// reports whether their MCP configuration already points at OpenPassword. Read-only:
/// it never writes another app's configuration. Config files are only checked for the
/// word "openpassword"; their contents never leave this function.
enum AgentDiscovery {
    enum Setup: String {
        case claudeCode, codex, mcpServersJSON, openCode, vsCode
    }

    struct Known {
        let id: String
        let name: String
        let bundleIDs: [String]
        let commands: [String]
        /// Paths relative to the home folder.
        let configs: [String]
        let setup: Setup
        let configHint: String
    }

    static let known: [Known] = [
        Known(id: "claude-code", name: "Claude Code", bundleIDs: [], commands: ["claude"],
              configs: [".claude.json"], setup: .claudeCode, configHint: "Run in Terminal"),
        Known(id: "claude-desktop", name: "Claude", bundleIDs: ["com.anthropic.claudefordesktop", "com.anthropic.claude"], commands: [],
              configs: ["Library/Application Support/Claude/claude_desktop_config.json"], setup: .mcpServersJSON,
              configHint: "~/Library/Application Support/Claude/claude_desktop_config.json"),
        Known(id: "codex", name: "Codex", bundleIDs: ["com.openai.codex"], commands: ["codex"],
              configs: [".codex/config.toml"], setup: .codex, configHint: "~/.codex/config.toml"),
        Known(id: "cursor", name: "Cursor", bundleIDs: ["com.todesktop.230313mzl4w4u92"], commands: ["cursor"],
              configs: [".cursor/mcp.json"], setup: .mcpServersJSON, configHint: "~/.cursor/mcp.json"),
        Known(id: "windsurf", name: "Windsurf", bundleIDs: ["com.exafunction.windsurf"], commands: ["windsurf"],
              configs: [".codeium/windsurf/mcp_config.json"], setup: .mcpServersJSON, configHint: "~/.codeium/windsurf/mcp_config.json"),
        Known(id: "vscode", name: "VS Code", bundleIDs: ["com.microsoft.VSCode"], commands: ["code"],
              configs: ["Library/Application Support/Code/User/mcp.json"], setup: .vsCode,
              configHint: "~/Library/Application Support/Code/User/mcp.json"),
        Known(id: "opencode", name: "OpenCode", bundleIDs: ["ai.opencode.desktop", "ai.opencode.app"], commands: ["opencode"],
              configs: [".config/opencode/opencode.json"], setup: .openCode, configHint: "~/.config/opencode/opencode.json"),
        Known(id: "gemini", name: "Gemini CLI", bundleIDs: [], commands: ["gemini"],
              configs: [".gemini/settings.json"], setup: .mcpServersJSON, configHint: "~/.gemini/settings.json"),
    ]

    private static let searchDirs: [String] = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", home + "/.local/bin", home + "/.npm-global/bin",
                home + "/.bun/bin", home + "/.claude/local", home + "/.opencode/bin", home + "/bin"]
    }()

    private static func findCommand(_ name: String) -> String? {
        for dir in searchDirs {
            let path = dir + "/" + name
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    private static func configMentionsOpenPassword(_ relative: String) -> Bool {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(relative)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber, size.intValue < 8 * 1024 * 1024,
              let data = try? Data(contentsOf: url) else { return false }
        return data.range(of: Data("openpassword".utf8)) != nil
    }

    /// The bundled stdio bridge agents launch. Falls back to the command name on PATH.
    static var bridgePath: String {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/openpassword-mcp").path
        return FileManager.default.isExecutableFile(atPath: helper) ? helper : "openpassword-mcp"
    }

    static func scan() -> [[String: Any]] {
        known.map { agent in
            var appPath: String?
            for id in agent.bundleIDs {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { appPath = url.path; break }
            }
            let commandPath = agent.commands.lazy.compactMap(findCommand).first
            var entry: [String: Any] = [
                "id": agent.id,
                "name": agent.name,
                "installed": appPath != nil || commandPath != nil,
                "kind": appPath != nil ? "app" : (commandPath != nil ? "cli" : "none"),
                "connected": agent.configs.contains(where: configMentionsOpenPassword),
                "setup": agent.setup.rawValue,
                "configHint": agent.configHint,
            ]
            if let appPath { entry["location"] = appPath }
            else if let commandPath { entry["location"] = commandPath }
            if let appPath, let icon = AgentLogo.iconDataURL(forAppAt: appPath) { entry["icon"] = icon }
            return entry
        }
    }
}
