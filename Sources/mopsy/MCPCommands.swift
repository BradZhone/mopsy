import Foundation
import MopsyMCP
import MopsyCore

/// `mopsy mcp` runs the MCP server on stdio; `mopsy mcp config` prints how to add it to common agents.
enum MCPCommands {
    static func run(_ args: [String]) -> Int32? {
        guard args.first == "mcp" else { return nil }
        if args.dropFirst().first == "config" { printConfig(); return 0 }
        if args.dropFirst().first == "install" { return install(Array(args.dropFirst(2))) }
        if args.dropFirst().first == "prompt" { print(MCPInstall.agentPrompt(exe: executable)); return 0 }
        // Agents read English best, and their transcripts are what the user sees quoted back.
        if ProcessInfo.processInfo.environment["MOPSY_LANG"] == nil { L10n.language = .en }
        MCPServer(version: SweepCommands.version).runStdio()
        return 0
    }

    /// The installed CLI's real path: agents launch it directly, so a symlink in ~/.local/bin is not enough.
    static var executable: String {
        (Bundle.main.executableURL?.resolvingSymlinksInPath().path) ?? "mopsy"
    }

    /// `mopsy mcp install [--only claude,codex,…] [--yes]`: adds Mopsy to every agent found here (or the ones named).
    static func install(_ args: [String]) -> Int32 {
        let yes = args.contains("--yes")
        var only: Set<String>? = nil
        if let i = args.firstIndex(of: "--only") {
            guard i + 1 < args.count else { fputs(tr("--only 后面要写 agent，比如 --only claude\n", "--only needs agents, e.g. --only claude\n"), stderr); return 2 }
            only = Set(args[i + 1].lowercased().split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) })
        }
        let exe = executable
        let all = MCPInstall.targets(home: agentHome, exe: exe, which: which, exists: { FileManager.default.fileExists(atPath: $0) })
        let targets = all.filter { only?.contains($0.id) ?? true }
        if let only {
            let unknown = only.subtracting(all.map(\.id))
            if !unknown.isEmpty {
                print(tr("这台电脑上没找到：\(unknown.sorted().joined(separator: ", "))（能接入的有 claude、codex、cursor、windsurf、gemini、zcode，要先装好它们）",
                         "Not found on this computer: \(unknown.sorted().joined(separator: ", ")) (supported: claude, codex, cursor, windsurf, gemini, zcode; install them first)"))
            }
        }
        guard !targets.isEmpty else {
            print(tr("没有找到可以自动接入的 agent。手动接入的方法：", "No agent found to set up automatically. To add Mopsy by hand:"))
            printConfig()
            return 1
        }
        // Claude Code and Codex also get Mopsy's hooks: the steward can then hold back heavy commands while memory is
        // nearly gone, and its messages reach the agent. --no-hooks leaves them out.
        let hookAgents = args.contains("--no-hooks") ? [] : targets.map(\.id).filter { $0 == "claude" || $0 == "codex" }
        print(tr("会把 Mopsy（\(exe) mcp）加到：", "Adds Mopsy (\(exe) mcp) to:"))
        for t in targets { print("  • \(t.name)  " + describe(t.method)) }
        for a in hookAgents {
            let file = MCPInstall.hookFile(a, home: agentHome)!.replacingOccurrences(of: agentHome, with: "~")
            print(tr("  • \(a == "claude" ? "Claude Code" : "Codex") 的 hook（\(file)）：内存快用完时，重活开始前先问 Mopsy",
                     "  • \(a == "claude" ? "Claude Code" : "Codex") hooks (\(file)): heavy commands check with Mopsy first when memory is nearly gone"))
        }
        if !yes {
            guard isatty(STDIN_FILENO) == 1 else {
                print(tr("确认请加 --yes 再运行。", "Run again with --yes to go ahead.")); return 3
            }
            print(tr("继续？[Y/n] ", "Go ahead? [Y/n] "), terminator: "")
            let a = (readLine() ?? "n").trimmingCharacters(in: .whitespaces).lowercased()
            guard a.isEmpty || a.hasPrefix("y") else { print(tr("没有改动。", "Nothing changed.")); return 1 }
        }
        var failed = 0
        for t in targets {
            switch apply(t.method, exe: exe) {
            case .success(let changed): print("  ✓ \(t.name)" + (changed ? "" : tr("（已经接入过了）", " (already set up)")))
            case .failure(let e): failed += 1; print("  ✗ \(t.name): \(e)")
            }
        }
        for a in hookAgents {
            switch installHooks(a, exe: exe) {
            case .success(let changed): print("  ✓ " + tr("\(a) 的 hook", "\(a) hooks") + (changed ? "" : tr("（已经装过了）", " (already set up)")))
            case .failure(let e): failed += 1; print("  ✗ " + tr("\(a) 的 hook", "\(a) hooks") + ": \(e)")
            }
        }
        print(tr("\n重启这些 agent（或开一个新会话）后，它们就能用 Mopsy 的工具了：status、can_start、register_task 等。",
                 "\nRestart those agents (or start a new session) and they can use Mopsy's tools: status, can_start, register_task and more."))
        return failed == 0 ? 0 : 1
    }

    static func describe(_ m: MCPInstall.Method) -> String {
        switch m {
        case .command(let c): return "(" + ([(c[0] as NSString).lastPathComponent] + c.dropFirst().prefix(5)).joined(separator: " ") + " …)"
        case .json(let path, _, _), .codexTOML(let path): return "(" + path.replacingOccurrences(of: agentHome, with: "~") + ")"
        }
    }

    static func apply(_ m: MCPInstall.Method, exe: String) -> Result<Bool, MCPInstall.InstallError> {
        switch m {
        case .command(let c):
            // `mcp add` refuses a name that exists: remove the old entry (it may point to a copy that moved).
            let removeArgs = c.contains("--scope") ? ["mcp", "remove", "--scope", "user", "mopsy"] : ["mcp", "remove", "mopsy"]
            _ = launch(c[0], removeArgs)
            guard let r = launch(c[0], Array(c.dropFirst())) else { return .failure(.init("couldn't run \(c[0])")) }
            return r.status == 0 ? .success(true) : .failure(.init(r.out.trimmingCharacters(in: .whitespacesAndNewlines)))
        case .json(let path, let keyPath, let extra):
            do {
                let data = FileManager.default.contents(atPath: path)
                guard let merged = try MCPInstall.mergeJSON(data, keyPath: keyPath, extra: extra, exe: exe) else { return .success(false) }
                try write(merged, to: path, backup: data)
                return .success(true)
            } catch { return .failure(.init("\(error)")) }
        case .codexTOML(let path):
            let data = FileManager.default.contents(atPath: path)
            guard let merged = MCPInstall.mergeCodexTOML(data.map { String(decoding: $0, as: UTF8.self) } ?? "", exe: exe) else { return .success(false) }
            do { try write(Data(merged.utf8), to: path, backup: data); return .success(true) } catch { return .failure(.init("\(error)")) }
        }
    }

    /// The home folder the agents use: they are Node and Rust programs that go by $HOME (%USERPROFILE% on Windows),
    /// which on macOS can differ from NSHomeDirectory().
    static var agentHome: String {
        let env = ProcessInfo.processInfo.environment
        #if os(Windows)
        return env["USERPROFILE"] ?? NSHomeDirectory()
        #else
        return env["HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory()
        #endif
    }

    static func installHooks(_ agent: String, exe: String) -> Result<Bool, MCPInstall.InstallError> {
        guard let path = MCPInstall.hookFile(agent, home: agentHome) else { return .failure(.init("unknown agent")) }
        do {
            var changed = false
            let data = FileManager.default.contents(atPath: path)
            if let merged = try MCPInstall.mergeHooks(data, exe: exe, agent: agent) { try write(merged, to: path, backup: data); changed = true }
            if agent == "codex" {
                let config = agentHome + "/.codex/config.toml"
                let old = FileManager.default.contents(atPath: config)
                if let on = MCPInstall.enableCodexHooks(old.map { String(decoding: $0, as: UTF8.self) } ?? "") {
                    try write(Data(on.utf8), to: config, backup: old); changed = true
                }
            }
            return .success(changed)
        } catch { return .failure(.init("\(error)")) }
    }

    /// Keeps the previous file next to it (`.mopsy-backup`, owner-only: these files can hold API keys), then
    /// replaces it in one step with the same permissions.
    static func write(_ data: Data, to path: String, backup: Data?) throws {
        let fm = FileManager.default
        let url = URL(fileURLWithPath: path)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let mode = (try? fm.attributesOfItem(atPath: path))?[.posixPermissions] as? Int
        if let backup {
            let b = path + ".mopsy-backup"
            try? fm.removeItem(atPath: b)
            guard fm.createFile(atPath: b, contents: backup, attributes: [.posixPermissions: 0o600]) else { throw MCPInstall.InstallError("couldn't save a backup next to it") }
        }
        try data.writeAtomically(to: url)
        try? fm.setAttributes([.posixPermissions: mode ?? 0o600], ofItemAtPath: path)
    }

    /// Runs an agent's CLI; on Windows npm installs them as .cmd files, which need cmd.exe.
    static func launch(_ path: String, _ args: [String]) -> (status: Int32, out: String)? {
        #if os(Windows)
        if path.lowercased().hasSuffix(".cmd") || path.lowercased().hasSuffix(".bat") {
            return runCommand(ProcessInfo.processInfo.environment["ComSpec"] ?? "C:\\Windows\\System32\\cmd.exe", ["/d", "/c", path] + args, timeout: 60)
        }
        #endif
        return runCommand(path, args, timeout: 60)
    }

    static func printConfig() {
        let exe = executable
        let jsonExe = exe.replacingOccurrences(of: "\\", with: "\\\\")
        print(tr("自动接入这台电脑上的 agent：mopsy mcp install（会先列出要改哪些文件）。或者把这句话发给你的 AI，让它自己接入：\n",
                 "To set up the agents on this computer automatically: mopsy mcp install (it lists what it changes first). Or send this to your AI and it sets itself up:\n"))
        print("  " + MCPInstall.agentPrompt(exe: exe) + "\n")
        print(tr("手动接入（任选其一）：\n", "By hand (pick yours):\n"))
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
