import Foundation
import MopsyKit
import MopsyCore
import MopsyPlugins

/// `mopsy sweep`, `mopsy history` and `mopsy --version`: the one-command flow. `sweep` is a dry run unless `--yes`.
enum SweepCommands {
    static func run(_ args: [String]) -> Int32? {
        if args.first == "--version" || args.first == "version" { print("mopsy \(version)"); return 0 }
        switch args.first {
        case "sweep":
            var settings = Settings.load()
            // Same knob as the default listing; the regression script uses it to sweep fresh test processes.
            if let i = args.firstIndex(of: "--min-age"), i + 1 < args.count, let v = Double(args[i + 1]) { settings.minAgeMinutes = v / 60 }
            return sweep(settings, yes: args.contains("--yes"), json: args.contains("--json"), demo: args.contains("--demo"))
        case "history": return history(limit: args.dropFirst().compactMap { Int($0) }.first ?? 20)
        default: return nil
        }
    }

    /// The version of the app bundle this CLI ships in; "dev" for a plain `swift build`.
    static var version: String {
        guard let exe = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return builtVersion }
        // …/Mopsy.app/Contents/Resources/mopsy → …/Mopsy.app/Contents/Info.plist
        let plist = exe.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Info.plist")
        guard let d = NSDictionary(contentsOf: plist), let v = d["CFBundleShortVersionString"] as? String else { return builtVersion }
        return v
    }

    /// `demo`: the made-up machine from `Demo`, for screenshots and recordings. It never signals anything.
    private static func sweep(_ settings: Settings, yes: Bool, json: Bool, demo: Bool = false) -> Int32 {
        let registry = PluginRegistry(Builtins.plugins())
        let found = demo ? Demo.findings.map { LeftoversPlugin.resource($0, Settings()) }
                         : registry.collect(CollectContext(settings: settings), only: [LeftoversPlugin.id]).resources
        // What a person may clean: rules not set to 只列出, not in use, with a clean action.
        let todo = found.filter { r in
            guard let s = r.suggestion, s.blockers.isEmpty, s.strength != .info, r.action(LeftoversPlugin.end.id) != nil else { return false }
            return true
        }
        let total = todo.reduce(UInt64(0)) { $0 + $1.cost.memory }
        let mem = demo ? Demo.stats : SystemStats.read()

        guard yes else {
            if json { return emit(Summary(dryRun: true, found: todo.count, cleaned: 0, failed: 0, freedBytes: 0, estimatedBytes: total, items: todo.map(\.title))) }
            if todo.isEmpty {
                print(tr("✓ 没有残留进程。内存 \(formatBytes(mem.memoryUsed)) / \(formatBytes(mem.totalMemory))，swap \(formatBytes(mem.swapUsed))",
                         "✓ No leftover processes. Memory \(formatBytes(mem.memoryUsed)) / \(formatBytes(mem.totalMemory)), swap \(formatBytes(mem.swapUsed))"))
                return 0
            }
            print(todo.count == 1 ? tr("预演：以下 1 个残留进程可以清理（没有结束任何进程）\n", "Dry run: 1 leftover process can be cleaned (nothing was ended)\n")
                                  : tr("预演：以下 \(todo.count) 个残留进程可以清理（没有结束任何进程）\n", "Dry run: \(todo.count) leftover processes can be cleaned (nothing was ended)\n"))
            for r in todo {
                print("  • \(r.title)  \(formatBytes(r.cost.memory))" + (r.subtitle.map { "  \($0)" } ?? ""))
                if let why = r.suggestion?.reasons.prefix(2), !why.isEmpty { print("    \(why.joined(separator: " · "))") }
            }
            print(tr("\n发现 \(todo.count) 个残留进程，约 \(formatBytes(total)) 内存可以腾出。确认清理：mopsy sweep --yes",
                     "\nFound \(countNoun(todo.count, "leftover process", "leftover processes")) holding about \(formatBytes(total)). To clean: mopsy sweep --yes"))
            return 0
        }

        if demo {
            for r in todo { print("  ✓ " + r.title) }
            print(tr("\n🧹 清掉 \(todo.count) 个残留进程，腾出约 \(formatBytes(total)) 内存",
                     "\n🧹 Swept \(countNoun(todo.count, "leftover process", "leftover processes")), freed about \(formatBytes(total))"))
            return 0
        }
        let broker = ActionBroker(registry: registry, settings: { settings }, journal: Journal())
        var cleaned = 0, failed: [String] = [], freed: UInt64 = 0
        for r in todo {
            let o = broker.perform(ActionRequest(resourceID: r.id, action: LeftoversPlugin.end.id, origin: .user, confirmed: true))
            if o.succeeded { cleaned += 1; freed += o.freedBytes } else { failed.append(tr("\(r.title)：\(o.message)", "\(r.title): \(o.message)")) }
            if !json { print((o.succeeded ? "  ✓ " : "  ✗ ") + (o.succeeded ? r.title : tr("\(r.title)：\(o.message)", "\(r.title): \(o.message)"))) }
        }
        if json { return emit(Summary(dryRun: false, found: todo.count, cleaned: cleaned, failed: failed.count, freedBytes: freed, estimatedBytes: total, items: todo.map(\.title))) }
        print(todo.isEmpty ? tr("✓ 没有残留进程", "✓ No leftover processes")
              : tr("\n🧹 清掉 \(cleaned) 个残留进程，腾出约 \(formatBytes(freed)) 内存", "\n🧹 Swept \(countNoun(cleaned, "leftover process", "leftover processes")), freed about \(formatBytes(freed))")
                + (failed.isEmpty ? "" : tr("；\(failed.count) 个失败", "; \(failed.count) failed")))
        if cleaned > 0 {
            let log = Paths.journalFile.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            print(tr("   记录在 \(log)，可以用 mopsy history 查看", "   Logged in \(log); see it with mopsy history"))
        }
        return failed.isEmpty ? 0 : 1
    }

    private struct Summary: Encodable {
        let dryRun: Bool
        let found, cleaned, failed: Int
        let freedBytes, estimatedBytes: UInt64
        let items: [String]
    }

    private static func history(limit: Int) -> Int32 {
        let entries = Journal().recent(limit)
        if entries.isEmpty { print(tr("还没有清理记录", "No cleanups yet")); return 0 }
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        for e in entries {
            let what = e.isContainers ? tr("容器 \(e.argv.joined(separator: ","))", "containers \(e.argv.joined(separator: ","))") : shortCommand(argv: e.argv, fallback: (e.executable as NSString).lastPathComponent)
            print("\(f.string(from: e.time))  \(e.kind.rawValue.padding(toLength: 20, withPad: " ", startingAt: 0)) \(short(what, 60))  \(formatBytes(e.bytes))")
        }
        return 0
    }

    private static func emit<T: Encodable>(_ v: T) -> Int32 {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do { print(String(data: try enc.encode(v), encoding: .utf8) ?? "{}"); return 0 }
        catch { fputs(tr("无法编码 JSON：\(error)\n", "Could not encode JSON: \(error)\n"), stderr); return 1 }
    }
}

/// "1 container", "3 containers". English only; Chinese text says "3 个容器" itself.
func countNoun(_ n: Int, _ one: String, _ many: String? = nil) -> String { plural(n, one, many ?? one + "s") }
