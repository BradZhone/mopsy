# Writing a Mopsy plugin

Plugins tell Mopsy about one family of things that use the Mac's resources, and what can be done about
them. They never act on their own: every action goes through the `ActionBroker`, which applies the same safety
rules for the menu bar, the CLI and AI agents. See [ARCHITECTURE.md](ARCHITECTURE.md) for how the pieces fit.

Today plugins are Swift types compiled into Mopsy (`Sources/SweepPlugins`). Declarative JSON packs and
out-of-process plugins in any language are planned.

## The contract

```swift
public protocol ResourcePlugin: AnyObject {
    var manifest: PluginManifest { get }
    func capability(for action: String) -> Capability?
    func collect(_ ctx: CollectContext) throws -> [Resource]
    func perform(_ action: String, on resource: Resource, _ ctx: ActionContext) -> ActionOutcome
}
```

- `collect` runs off the main thread, must be read-only, and should be fast. Use the shared snapshot in
  `CollectContext` (`ctx.table`, `ctx.before`, `ctx.inputs`) instead of taking your own. If you report
  processes another plugin would also count, call `ctx.claim(pids)`.
- Return resources with ids that stay stable while the thing exists. For processes, embed
  `ProcIdentity.key` (`pid@start-time`) so a recycled pid can never match.
- Keep whatever `perform` needs (the original process tree, container ids) in your plugin, keyed by the
  resource's local id, and look it up in `perform`. If it is not there, refuse.
- `perform` is called only after the broker's checks pass. Re-verify identity right before signalling
  (the kernel's `reap`, `terminateAppUsage`, `pauseJob` already do), and journal what you did with
  `ctx.journal`.

## Choosing a risk tier

| Tier | Use for | Who may run it without asking |
| --- | --- | --- |
| `.reversible` | pause/resume, unload a model, suspend a VM | the user; rules and agents within their autonomy |
| `.restartable` | end a leftover, quit an app, stop a service, clear a regenerable cache | rules on high-confidence suggestions; agents only if the user raised their autonomy |
| `.destructive` | force quit, delete files (to Trash) | only a person, after confirming |

Set `automatable: false` for actions only a person should start whatever the risk, such as stopping
containers or ending a running task.

## Capabilities

Declare everything the plugin's actions need in `manifest.capabilities`, and map each action to one in
`capability(for:)`. The broker refuses actions whose capability is missing. Ask for `processes.environment`
only if you really read environment variables: they often contain secrets.

## Example

A minimal plugin that reports one row and supports no actions:

```swift
import MopsyKit

final class UptimePlugin: ResourcePlugin {
    let manifest = PluginManifest(id: "example.uptime", name: "Uptime", summary: "How long since the last restart",
                                  kinds: [.service], audience: .everyone, capabilities: [])
    func collect(_ ctx: CollectContext) throws -> [Resource] {
        [Resource(plugin: manifest.id, localID: "boot", kind: .service, title: "Uptime",
                  subtitle: "\(Int(ProcessInfo.processInfo.systemUptime / 86400)) days")]
    }
}
```

Register it in `Builtins.plugins()`, then check it with:

```bash
swift run mopsy plugins
swift run mopsy resources --plugin example.uptime
```

## Tests

Add Swift Testing tests next to `Tests/SweepCoreTests/PluginKitTests.swift`. Feed `collect` a synthetic
`CollectContext` (see the `context()` helper there) so tests never depend on what runs on your machine, and
never signal processes you did not start in the test.
