import Foundation
import MopsyCore

/// The plugins a host loaded, and the resources they reported last.
public final class PluginRegistry {
    public let plugins: [ResourcePlugin]
    /// Plugins that were not loaded, with the reason (duplicate id, wrong API version).
    public let rejected: [String: String]
    private let lock = NSLock()
    private var latest: [String: Resource] = [:]

    public init(_ candidates: [ResourcePlugin], platform: Platform = .current) {
        var kept: [ResourcePlugin] = [], rejected: [String: String] = [:], ids = Set<String>()
        for p in candidates {
            let m = p.manifest
            if m.apiVersion != pluginAPIVersion {
                rejected[m.id] = tr("插件 API 版本 \(m.apiVersion)，这个版本的 Mopsy 需要 \(pluginAPIVersion)",
                                   "Plugin API version \(m.apiVersion); this version of Mopsy needs \(pluginAPIVersion)")
            } else if !m.platforms.contains(platform) {
                rejected[m.id] = tr("只支持 " + m.platforms.map(\.rawValue).sorted().joined(separator: "、"),
                                   "Only supports " + m.platforms.map(\.rawValue).sorted().joined(separator: ", "))
            } else if m.id.isEmpty || m.id.contains(":") {
                rejected[m.id] = tr("插件 id 不能为空，也不能含冒号", "Plugin id can't be empty or contain a colon")
            } else if !ids.insert(m.id).inserted {
                rejected[m.id] = tr("和已加载的插件 id 重复", "Same id as a plugin already loaded")
            } else {
                kept.append(p)
            }
        }
        plugins = kept
        self.rejected = rejected
    }

    public func plugin(_ id: String) -> ResourcePlugin? { plugins.first { $0.manifest.id == id } }

    public func isEnabled(_ id: String, _ settings: Settings) -> Bool {
        plugin(id) != nil && !settings.disabledPlugins.contains(id)
    }

    public struct Collection {
        public let resources: [Resource]
        /// Plugin id → error. One failing plugin never hides the others' results.
        public let failures: [String: String]
        public let takenAt: Date
    }

    /// Runs every enabled plugin (or only `only`) against one shared context.
    public func collect(_ ctx: CollectContext, only: Set<String>? = nil) -> Collection {
        var all: [Resource] = [], failures: [String: String] = [:]
        var ran = Set<String>()
        for p in plugins where isEnabled(p.manifest.id, ctx.settings) && (only?.contains(p.manifest.id) ?? true) {
            ran.insert(p.manifest.id)
            do {
                // A plugin may only report resources under its own id, so it can't shadow another plugin's.
                all += try p.collect(ctx).filter { $0.plugin == p.manifest.id }
            } catch {
                failures[p.manifest.id] = String(describing: error)
            }
        }
        lock.lock()
        latest = latest.filter { !ran.contains($0.value.plugin) }
        for r in all { latest[r.id] = r }
        lock.unlock()
        return Collection(resources: all, failures: failures, takenAt: ctx.now)
    }

    /// The resource as last collected. Actions are only ever performed on these.
    public func resource(_ id: String) -> Resource? {
        lock.lock(); defer { lock.unlock() }
        return latest[id]
    }
}
