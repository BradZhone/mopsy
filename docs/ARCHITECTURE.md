# How Mopsy is built

A short map for contributors. It describes the code as it is; [PLUGINS.md](PLUGINS.md) shows how to extend it.

## Layers

```
 Surfaces    MopsyApp (menu bar)        mopsy (CLI)
             ───────────────┬──────────────────────┬──────
 Plugin API  MopsyKit: Resource · ActionDescriptor · RiskTier · Capability
                           PluginRegistry · ActionBroker
             ───────────────┴──────────────────────┴──────
 Plugins     MopsyPlugins: leftovers · jobs · apps · ai-agents · local-models · containers
             ─────────────────────────────────────────────
 Kernel      MopsyCore: ProcTable · SystemStats · Scanner/Rules/Policy · Reaper · Journal · Settings
```

- **Kernel (`MopsyCore`)** reads the machine and owns the dangerous primitives: process snapshots,
  `pid@start-time` identities, freezing and ending process trees, pausing jobs, quitting apps, the Docker API
  client, the journal and the settings file.
- **Plugin API (`MopsyKit`)** is what a plugin sees. A plugin reports `Resource`s, each with the
  `ActionDescriptor`s it supports, and carries out an action when the broker asks.
- **Plugins (`MopsyPlugins`)** wrap kernel features as resource families. They hold no UI code.
- **Surfaces** never call plugins' actions directly. They send an `ActionRequest` to the `ActionBroker`.

## The broker is the only way to act

`ActionBroker.perform` refuses unless all of these hold:

1. The resource is in the plugin's **latest** collection (stale ids, including recycled pids, never match).
2. The plugin is enabled, the resource belongs to the current user, and it offers the action.
3. The plugin's manifest declares the capability that action needs.
4. The request's origin is allowed at the action's risk tier:

| Tier | Person | Rule set to 自动 | AI agent |
| --- | --- | --- | --- |
| `reversible` (pause, unload) | runs | runs on `auto` suggestions | runs within `agentAutonomy` |
| `restartable` (end leftover, quit app, stop) | needs confirmation | runs on `auto` suggestions, unless manual-only | needs the user, unless autonomy was raised |
| `destructive` (force quit, delete) | needs confirmation | never | never; the user must click |

Plugins then re-check identity right before signalling (the kernel primitives do this) and write a journal entry.

## Process safety, unchanged since v0.1

- Every signal targets a `pid + start time` identity, re-checked immediately before sending.
- Trees are frozen (SIGSTOP) and re-scanned before SIGTERM, then SIGKILL; anything left is continued (SIGCONT).
- Terminal multiplexers, launchd jobs, registered apps' main executables and protect patterns are never leftovers.
- Root and other users' processes are display-only. Mopsy never asks for administrator rights.

## Where things live

| Path | What |
| --- | --- |
| `Sources/MopsyCore/Linux.swift` | the Linux kernel: the same `ProcTable`, `SystemStats`, `SocketMap`, `startTime(of:)` and `systemUptime()` read from /proc, PSI and /proc/net/tcp |
| `Sources/MopsyCore` | kernel: `Agents` (AI agent recognition), `ProcTable`, `System`, `Sockets`, `Launchd`, `Rules`, `Scanner`, `Policy`, `Reaper`, `HeavyJobs`, `AppControl`, `Docker*`, `Journal`, `Settings`, `Present` |
| `Sources/MopsyKit` | `Model` (resources, actions, outcomes), `Plugin` (manifest, capabilities, contexts), `Registry`, `Broker`, `Coordination` (tasks agents register, requests waiting for the user; small owner-only JSON files shared by the app, CLI and MCP server) |
| `Sources/MopsyPlugins` | built-in plugins and `Builtins.plugins()` |
| `Sources/MopsyApp` | menu bar app: `AppModel` (timers, scans, broker calls), `PanelView`, `SettingsView`, `Notifier` |
| `Sources/MopsyMCP` | `mopsy mcp`: MCP server over stdio; agents act with `ActionOrigin.agent`, and requests beyond `agentAutonomy` become `PendingAction`s the app shows for approval |
| `Sources/MopsySteward` | the optional assistant: `LLMClient` (OpenAI and Anthropic wire formats), `Steward` (tool loop over the MCP tools, memory, daily budget), `Redactor`, `Keychain` |
| `Sources/MopsyPanel` | `mopsy panel`: a loopback-only HTTP server (`HTTPServer`), the API over the broker (`Panel`: token, Host and Origin checks), the page (`PanelAssets`, `PanelScript`) and `PanelDemo` |
| `Sources/mopsy` | CLI; `PluginCommands` handles `plugins`, `resources` and `act` |
| `Tests/MopsyTests` | Swift Testing suites; `ReaperTests`, `HeavyJobTests` and `AppControlTests` start real throwaway processes |
| `scripts/` | `build-app.sh`, `install.sh`, `install-release.sh`, `regression.sh` (end-to-end with real orphan processes), `update-tap.sh`, and generators for the icon, terminal GIFs and social preview |
| `docs/releases/` | release notes, one file per version; the release workflow publishes `docs/releases/<version>.md` |
