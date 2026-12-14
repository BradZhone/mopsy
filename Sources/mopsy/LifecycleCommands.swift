import Foundation
import MopsyCore

/// `mopsy update`, `mopsy remove` and `mopsy status`, plus the menu bare `mopsy` shows in a terminal.
enum LifecycleCommands {
    static func run(_ args: [String]) -> Int32? {
        switch args.first {
        case "update": return update(checkOnly: args.contains("--check"))
        case "remove", "uninstall": return remove(yes: args.contains("--yes"))
        case "status": return status()
        default: return nil
        }
    }

    // MARK: Where this copy lives

    /// …/Mopsy.app when the CLI runs from inside an app bundle; nil for a development build.
    static var appBundle: URL? {
        guard let exe = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        let app = exe.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return app.pathExtension == "app" ? app : nil
    }

    /// Installed with Homebrew: then Homebrew owns updates and removal.
    static var installedByHomebrew: Bool {
        ["/opt/homebrew/Caskroom/mopsy", "/usr/local/Caskroom/mopsy"].contains { FileManager.default.fileExists(atPath: $0) }
    }

    /// The newest release's version, from the GitHub API (some networks block github.com but not the API).
    static func latestVersion() -> String? {
        guard let curl = which("curl"),
              let r = runCommand(curl, ["-fsSL", "--max-time", "20", "-H", "Accept: application/vnd.github+json",
                                        "https://api.github.com/repos/BradZhone/mopsy/releases/latest"], timeout: 25),
              r.status == 0,
              let o = try? JSONSerialization.jsonObject(with: Data(r.out.utf8)) as? [String: Any],
              let tag = o["tag_name"] as? String, tag.hasPrefix("v") else { return nil }
        return String(tag.dropFirst())
    }

    /// 0.10.0 > 0.9.2: compares numerically, part by part.
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: Commands

    static func update(checkOnly: Bool) -> Int32 {
        let current = SweepCommands.version
        guard let latest = latestVersion() else {
            print(tr("连不上 GitHub，没法检查更新。", "Couldn’t reach GitHub to check for updates."))
            return 1
        }
        guard isNewer(latest, than: current) else {
            print(tr("已经是最新版（\(current)）。", "Already up to date (\(current))."))
            return 0
        }
        print(tr("有新版本：\(current) → \(latest)", "Update available: \(current) → \(latest)"))
        if checkOnly { return 0 }
        if installedByHomebrew {
            print(tr("这份 Mopsy 是用 Homebrew 装的，请运行：brew upgrade --cask mopsy", "This Mopsy was installed with Homebrew; run: brew upgrade --cask mopsy"))
            return 0
        }
        #if os(Linux)
        print(tr("运行这条命令更新：", "To update, run:") + "\n  curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --prefix \(linkDirectory)")
        return 0
        #elseif os(Windows)
        print(tr("从这里下载 mopsy-\(latest)-windows-x86_64.zip，退出所有 mopsy 后用解压出来的文件替换现在这个文件夹里的：",
                 "Download mopsy-\(latest)-windows-x86_64.zip from here, quit every mopsy, and replace the files in this folder with the ones inside:")
              + "\n  https://github.com/BradZhone/mopsy/releases/latest")
        return 0
        #else
        guard let app = appBundle else {
            print(tr("这是开发版本，请用 git pull && ./scripts/install.sh 更新。", "This is a development build; update with git pull && ./scripts/install.sh."))
            return 1
        }
        return installer(["--version", latest, "--apps", app.deletingLastPathComponent().path, "--prefix", linkDirectory])
        #endif
    }

    static func remove(yes: Bool) -> Int32 {
        if installedByHomebrew {
            print(tr("这份 Mopsy 是用 Homebrew 装的，请运行：brew uninstall --cask mopsy", "This Mopsy was installed with Homebrew; run: brew uninstall --cask mopsy"))
            return 0
        }
        #if os(Windows)
        // A running .exe can't delete itself.
        let exe = Bundle.main.executableURL?.path ?? "mopsy.exe"
        print(tr("退出所有 mopsy 后删除 \(exe) 即可；设置和清理记录在 \(Paths.supportDir.path) 和 \(Paths.logsDir.path)。",
                 "Quit every mopsy, then delete \(exe). Settings and history are in \(Paths.supportDir.path) and \(Paths.logsDir.path)."))
        return 0
        #elseif os(Linux)
        let exe = Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? ""
        guard yes else {
            print(tr("会删除 \(exe)；设置和清理记录会保留。确认请运行：mopsy remove --yes", "This deletes \(exe); settings and history are kept. To confirm: mopsy remove --yes"))
            return 3
        }
        do { try FileManager.default.removeItem(atPath: exe); print(tr("已删除 \(exe)", "Removed \(exe)")); return 0 }
        catch { print(error.localizedDescription); return 1 }
        #else
        guard let app = appBundle else { print(tr("这是开发版本，没有安装可以移除。", "This is a development build; nothing is installed.")); return 1 }
        guard yes else {
            print(tr("会退出并删除 \(app.path)、命令行链接和开机自启；设置和清理记录会保留。确认请运行：mopsy remove --yes",
                     "This quits and deletes \(app.path), the command-line link and the login item; settings and history are kept. To confirm: mopsy remove --yes"))
            return 3
        }
        return installer(["--uninstall", "--apps", app.deletingLastPathComponent().path, "--prefix", linkDirectory])
        #endif
    }

    /// Where the `mopsy` link that launched us lives (~/.local/bin by default).
    static var linkDirectory: String {
        let invoked = URL(fileURLWithPath: CommandLine.arguments[0])
        let dir = invoked.deletingLastPathComponent().path
        return dir.contains(".app/") || dir == "." ? NSHomeDirectory() + "/.local/bin" : dir
    }

    /// Runs the installer bundled in the app, with the terminal attached so its progress shows.
    static func installer(_ args: [String]) -> Int32 {
        guard let script = appBundle?.appendingPathComponent("Contents/Resources/install-release.sh").path,
              FileManager.default.fileExists(atPath: script) else {
            print(tr("这个版本没有带安装脚本，请从 README 里的命令重新安装。", "This build has no installer; reinstall with the command in the README."))
            return 1
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script] + args
        do { try p.run() } catch { return 1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    static func status() -> Int32 {
        let paging = PagingSampler()
        _ = paging.sample(SystemStats.read())
        Thread.sleep(forTimeInterval: 1)
        let s = SystemStats.read()
        let rate = paging.sample(s)
        let risk = MemoryRisk.assess(s, uptime: systemUptime(), paging: rate)
        print(tr("内存 \(formatBytes(s.memoryUsed)) / \(formatBytes(s.totalMemory))   swap \(formatBytes(s.swapUsed)) / \(formatBytes(s.swapTotal))   换页 \(formatBytes(UInt64(rate)))/秒   压力 \(s.pressure.label)",
                 "Memory \(formatBytes(s.memoryUsed)) / \(formatBytes(s.totalMemory))   swap \(formatBytes(s.swapUsed)) / \(formatBytes(s.swapTotal))   paging \(formatBytes(UInt64(rate)))/s   pressure \(s.pressure.label)"))
        print(risk.level == .none ? tr("✓ 内存够用", "✓ Memory is fine") : "⚠ " + risk.headline)
        let apps = appUsage(ProcTable.snapshot(.usage), top: 5)
        if !apps.isEmpty {
            print(tr("\n占内存最多：", "\nUsing the most memory:"))
            for a in apps { print("  \(formatBytes(a.bytes).padding(toLength: 7, withPad: " ", startingAt: 0)) \(a.name)") }
        }
        return 0
    }

    // MARK: Menu

    /// Bare `mopsy` in a terminal: a short menu. Piped or run by an agent, it prints the listing as before.
    static func menuIfInteractive(_ args: [String]) -> Int32? {
        guard args.isEmpty, isatty(STDIN_FILENO) == 1, isatty(STDOUT_FILENO) == 1 else { return nil }
        let items: [(String, String, [String])] = [
            ("1", tr("看看为什么卡", "Why is my Mac slow?"), ["status"]),
            ("2", tr("预演清理（不结束任何进程）", "Dry-run a sweep (ends nothing)"), ["sweep"]),
            ("3", tr("清理残留进程", "Sweep leftover processes"), ["sweep", "--yes"]),
            ("4", tr("所有资源和可做的操作", "Everything Mopsy sees, with actions"), ["resources"]),
            ("5", tr("清理记录", "Cleanup history"), ["history"]),
            ("6", tr("接入 AI agent（MCP）", "Connect an AI agent (MCP)"), ["mcp", "config"]),
            ("7", tr("检查更新", "Check for updates"), ["update", "--check"]),
        ]
        print("🧹 Mopsy \(SweepCommands.version)\n")
        for (k, title, _) in items { print("  \(k)  \(title)") }
        print(tr("  q  退出\n\n选择：", "  q  Quit\n\nChoose: "), terminator: "")
        guard let line = readLine()?.trimmingCharacters(in: .whitespaces), let pick = items.first(where: { $0.0 == line }) else { return 0 }
        print()
        let exe = Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = pick.2
        do { try p.run() } catch { return 1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}
