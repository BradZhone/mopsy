import Foundation
import MopsyKit
import MopsyCore
import MopsyPlugins

/// `mopsy plugins`, `mopsy resources` and `mopsy act`: the plugin registry from the command line.
/// Everything goes through the same `ActionBroker` as the menu bar app.
enum PluginCommands {
    static func run(_ args: [String]) -> Int32? {
        switch args.first {
        case "plugins": return plugins(json: args.contains("--json"))
        case "resources": return resources(args)
        // `mopsy disk`: the developer caches Mopsy can clean, biggest first.
        case "disk": return resources(["resources", "--plugin", "disk"] + args.dropFirst().filter { $0 == "--json" })
        case "act": return act(args)
        default: return nil
        }
    }

    private static func makeRegistry() -> PluginRegistry { PluginRegistry(Builtins.plugins()) }

    private static func plugins(json: Bool) -> Int32 {
        let registry = makeRegistry()
        let settings = Settings.load()
        if json {
            struct P: Encodable { let manifest: PluginManifest; let enabled: Bool }
            return emit(registry.plugins.map { P(manifest: $0.manifest, enabled: registry.isEnabled($0.manifest.id, settings)) })
        }
        for p in registry.plugins {
            let m = p.manifest
            print("\(registry.isEnabled(m.id, settings) ? "●" : "○") \(m.id)  \(m.name) v\(m.version)  [\(m.audience.rawValue)] [\(m.platforms.map(\.rawValue).sorted().joined(separator: ","))]")
            print("    \(m.summary)")
            print(tr("    权限：", "    permissions: ") + "\(m.capabilities.map(\.rawValue).sorted().joined(separator: ", "))")
        }
        for (file, why) in PackPlugin.load().errors { print("✗ \(file)：\(why)") }
        print(tr("\n插件文件夹：", "\nPlugin folder: ") + PackPlugin.directory.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
        for (id, why) in registry.rejected { print(tr("✗ \(id)：\(why)", "✗ \(id): \(why)")) }
        return 0
    }

    private static func collect(_ args: [String], registry: PluginRegistry) -> PluginRegistry.Collection {
        let only = value(after: "--plugin", in: args).map { Set($0.split(separator: ",").map(String.init)) }
        let ctx = CollectContext(settings: Settings.load(), includeOtherUsers: args.contains("--others"))
        return registry.collect(ctx, only: only)
    }

    private static func resources(_ args: [String]) -> Int32 {
        let c = collect(args, registry: makeRegistry())
        if args.contains("--json") {
            struct Out: Encodable { let resources: [Resource]; let failures: [String: String] }
            return emit(Out(resources: c.resources, failures: c.failures))
        }
        for (plugin, rows) in Dictionary(grouping: c.resources, by: \.plugin).sorted(by: { $0.key < $1.key }) {
            print(tr("\n## \(plugin)（\(rows.count)）", "\n## \(plugin) (\(rows.count))"))
            for r in rows {
                let cpu = r.cost.cpu.map { String(format: "  CPU %.0f%%", $0) } ?? ""
                let size = r.cost.memory == 0 && (r.cost.disk ?? 0) > 0 ? tr("磁盘 \(formatBytes(r.cost.disk!))", "disk \(formatBytes(r.cost.disk!))") : formatBytes(r.cost.memory)
                print("\(r.title)  \(size)\(cpu)  \(r.owner == .user ? "" : tr("（\(r.owner.rawValue)）", "(\(r.owner.rawValue))"))")
                print("  id  \(r.id)")
                if let s = r.subtitle, !s.isEmpty { print("  \(s)") }
                if let s = r.suggestion { print(tr("  建议", "  suggest") + "[\(s.strength.rawValue)] " + (s.blockers.first.map { "✗ " + $0 } ?? s.reasons.prefix(2).joined(separator: " · "))) }
                if !r.actions.isEmpty { print(tr("  操作  ", "  actions  ") + r.actions.map { tr("\($0.id)（\($0.title)，\($0.risk.label)）", "\($0.id) (\($0.title), \($0.risk.label))") }.joined(separator: "  ")) }
            }
        }
        for (id, why) in c.failures { fputs(tr("插件 \(id) 出错：\(why)\n", "Plugin \(id) failed: \(why)\n"), stderr) }
        return 0
    }

    /// `mopsy act RESOURCE-ID ACTION [--yes]`. Without `--yes` anything above 可撤销 only says it needs confirming.
    private static func act(_ args: [String]) -> Int32 {
        let rest = args.dropFirst().filter { !$0.hasPrefix("--") }
        guard rest.count == 2 else { print(tr("用法：mopsy act 资源id 操作 [--yes]（资源 id 见 mopsy resources）", "Usage: mopsy act RESOURCE-ID ACTION [--yes] (resource ids: mopsy resources)")); return 2 }
        let id = rest[rest.startIndex], action = rest[rest.startIndex + 1]
        let registry = makeRegistry()
        guard let plugin = id.split(separator: ":").first.map(String.init) else { return 2 }
        _ = collect(["--plugin", plugin] + (args.contains("--others") ? ["--others"] : []), registry: registry)
        let broker = ActionBroker(registry: registry, settings: { Settings.load() }, journal: Journal())
        let out = broker.perform(ActionRequest(resourceID: id, action: action, origin: .user, confirmed: args.contains("--yes")))
        if args.contains("--json") { _ = emit(out) } else {
            print(out.message + (out.status == .needsConfirmation ? tr("。确认要执行就加上 --yes", ". Add --yes to go ahead") : ""))
        }
        return out.succeeded ? 0 : out.status == .needsConfirmation ? 3 : 1
    }

    private static func value(after flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    private static func emit<T: Encodable>(_ v: T) -> Int32 {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do { print(String(data: try enc.encode(v), encoding: .utf8) ?? "{}"); return 0 }
        catch { fputs(tr("无法编码 JSON：\(error)\n", "Could not encode JSON: \(error)\n"), stderr); return 1 }
    }
}
