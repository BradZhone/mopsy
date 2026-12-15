import Foundation
import MopsyMCP
import MopsyCore

/// `mopsy mcp` runs the MCP server on stdio; `mopsy mcp config` prints how to add it to common agents.
enum MCPCommands {
    static func run(_ args: [String]) -> Int32? {
        guard args.first == "mcp" else { return nil }
        if args.dropFirst().first == "config" { printConfig(); return 0 }
        // Agents read English best, and their transcripts are what the user sees quoted back.
        if ProcessInfo.processInfo.environment["MOPSY_LANG"] == nil { L10n.language = .en }
        MCPServer(version: SweepCommands.version).runStdio()
        return 0
    }

    /// The installed CLI's real path: agents launch it directly, so a symlink in ~/.local/bin is not enough.
    static var executable: String {
        (Bundle.main.executableURL?.resolvingSymlinksInPath().path) ?? "mopsy"
    }

    static func printConfig() {
        let exe = executable
        let jsonExe = exe.replacingOccurrences(of: "\\", with: "\\\\")
        print(tr("把 Mopsy 加到 AI agent（任选其一）：\n", "Add Mopsy to an AI agent (pick yours):\n"))
        print("Claude Code:\n  claude mcp add --scope user mopsy -- \"\(exe)\" mcp\n")
        print("Codex:\n  codex mcp add mopsy -- \"\(exe)\" mcp\n")
        print("Cursor (~/.cursor/mcp.json), Windsurf, Cline and others:")
        print("""
          {
            "mcpServers": {
              "mopsy": { "command": "\(jsonExe)", "args": ["mcp"] }
            }
          }
        """)
        #if os(macOS)
        print(tr("\nagent 不用问你就能做什么，在 Mopsy 设置 → AI 里调整；需要你确认的操作会出现在菜单栏面板里。",
                 "\nChoose what agents may do without asking in Mopsy Settings → AI; anything else waits for you in the menu bar panel."))
        #else
        print(tr("\nagent 不用问你就能做什么，用 mopsy config agent.autonomy 0|1|2 调整；需要你确认的操作会出现在托盘图标的面板里（mopsy tray）。",
                 "\nChoose what agents may do without asking with mopsy config agent.autonomy 0|1|2; anything else waits for you in the tray icon's panel (mopsy tray)."))
        #endif
    }
}
