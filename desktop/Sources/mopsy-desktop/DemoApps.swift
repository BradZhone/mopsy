import MopsyCore
import MopsyKit
import MopsyPanel
import MopsyPlugins

/// `--demo` adds the made-up apps (`Demo.apps`) to `PanelDemo`'s plugins, so the window shows its apps section as it
/// would on a real desktop. Like the rest of the demo, actions only pretend.
final class DemoApps: ResourcePlugin {
    let manifest = PluginManifest(id: "apps", name: tr("App", "Apps"), summary: "demo", kinds: [.app], audience: .everyone,
                                  capabilities: [.readProcesses], platforms: Set(MopsyKit.Platform.allCases))

    func capability(for action: String) -> Capability? { .readProcesses }

    func collect(_ ctx: CollectContext) throws -> [Resource] {
        Demo.apps.map { a in
            Resource(plugin: "apps", localID: a.name, kind: .app, title: a.name,
                     subtitle: tr("\(a.processes) 个进程", "\(plural(a.processes, "process", "processes"))"), cost: Cost(memory: a.bytes),
                     actions: [AppsPlugin.quit, AppsPlugin.forceQuit])
        }
    }

    func perform(_ action: String, on r: Resource, _ ctx: ActionContext) -> ActionOutcome {
        ActionOutcome(.done, tr("演示模式：没有真的执行「\(r.title)」", "Demo mode: nothing was done to “\(r.title)”"))
    }

    /// PanelDemo's plugins with the apps third, where the real registry has them.
    static func registry() -> PluginRegistry {
        var plugins = PanelDemo.registry().plugins
        plugins.insert(DemoApps(), at: min(2, plugins.count))
        return PluginRegistry(plugins)
    }
}
