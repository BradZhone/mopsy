# Writing a Mopsy plugin

Plugins tell Mopsy about one family of things that use the computer's resources, and what can be done about
them. They never act on their own: every action goes through the `ActionBroker`, which applies the same safety
rules for the panels, the CLI and AI agents. See [ARCHITECTURE.md](ARCHITECTURE.md) for how the pieces fit.

There are three ways to add one:

1. **A JSON pack** (no code): recognize your own processes by command line and offer Stop.
2. **An external plugin** (any language): an executable that answers JSON-RPC on stdin/stdout.
3. **A Swift plugin** compiled into Mopsy (`Sources/MopsyPlugins`), for anything that needs the full API.

Packs and external plugins go in the `plugins` folder next to the settings file and load at the next launch
(the CLI loads them every run): `~/Library/Application Support/Mopsy/plugins/` on a Mac,
`~/.local/share/mopsy/plugins/` on Linux, `%APPDATA%\Mopsy\plugins\` on Windows. `mopsy plugins` lists them, with any errors.

## JSON packs

`plugins/acme.json`:

```json
{
  "id": "acme.workers",
  "name": "Acme workers",
  "summary": "Background workers from the Acme monorepo",
  "apiVersion": 1,
  "processes": [
    { "title": "Acme queue worker", "match": "node .*acme/worker\\.js", "stop": true },
    { "title": "Acme dev proxy", "match": "acme-proxy", "port": 8443 }
  ]
}
```

- `match` is a case-insensitive regular expression against the full command line; only the current user's
  processes are considered, and a match's children count as part of its tree.
- `port` (optional) also requires the tree to listen on that TCP port.
- `stop: true` adds a manual Stop that ends the tree through the kernel: identity-checked, frozen first, journaled.
- A pack cannot run commands, read files or use the network.

## External plugins

Name the executable `something.plugin`, make it executable (`chmod +x`), and put it in the plugins folder. Mopsy
starts it for each call, writes one JSON-RPC 2.0 request line, reads one line back, and stops it after a few
seconds if it hangs.

| Method | Result |
| --- | --- |
| `describe` | `{"id", "name", "summary", "apiVersion": 1}` |
| `collect` | `{"resources": [{"id", "title", "subtitle"?, "memory_bytes"?, "pid"?, "actions"?: ["stop"]}]}` |
| `perform` | params `{"id", "action"}`; any result. Sent before Mopsy stops the process, so you can shut it down gracefully |

Stop is only offered for a `pid` that belongs to the current user and exists at collect time; Mopsy pins its start
time, so a recycled pid is never hit. A minimal plugin in shell:

```sh
#!/bin/sh
read line
case "$line" in
  *describe*) echo '{"jsonrpc":"2.0","id":1,"result":{"id":"demo","name":"Demo","apiVersion":1}}' ;;
  *collect*)  echo '{"jsonrpc":"2.0","id":1,"result":{"resources":[{"id":"x","title":"Something","memory_bytes":1048576}]}}' ;;
  *)          echo '{"jsonrpc":"2.0","id":1,"result":{}}' ;;
esac
```

## Swift plugins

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

Add Swift Testing tests next to `Tests/MopsyTests/PluginKitTests.swift`. Feed `collect` a synthetic
`CollectContext` (see the `context()` helper there) so tests never depend on what runs on your machine, and
never signal processes you did not start in the test.
