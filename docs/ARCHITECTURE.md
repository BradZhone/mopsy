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
| `Sources/MopsyCore/Windows.swift`, `WindowsShim.swift` | the Windows kernel: Toolhelp, GetProcessTimes, private bytes, the token's user, and the command line, working directory and environment from the PEB for `ProcTable`; GlobalMemoryStatusEx and the commit charge for `SystemStats`; GetExtendedTcpTable for `SocketMap`; and `kill`/`getuid` over Win32 so the shared code stays the same |
| `Sources/MopsyCore/Linux.swift` | the Linux kernel: the same `ProcTable`, `SystemStats`, `SocketMap`, `startTime(of:)` and `systemUptime()` read from /proc, PSI and /proc/net/tcp |
| `Sources/MopsyCore` | kernel: `Agents` (AI agent recognition), `ProcTable`, `System`, `Sockets`, `Launchd`, `Rules`, `Scanner`, `Policy`, `Reaper`, `HeavyJobs`, `AppControl`, `Docker*`, `Journal`, `Settings`, `Present` |
| `Sources/MopsyKit` | `Model` (resources, actions, outcomes), `Plugin` (manifest, capabilities, contexts), `Registry`, `Broker`, `Coordination` (tasks agents register, requests waiting for the user; small owner-only JSON files shared by the app, CLI and MCP server) |
| `Sources/MopsyPlugins` | built-in plugins and `Builtins.plugins()` |
| `Sources/MopsyApp` | menu bar app: `AppModel` (timers, scans, broker calls), `PanelView`, `SettingsView`, `Notifier` |
| `Sources/MopsyMCP` | `mopsy mcp`: MCP server over stdio; agents act with `ActionOrigin.agent`, and requests beyond `agentAutonomy` become `PendingAction`s the app shows for approval |
| `Sources/MopsySteward` | the optional assistant: `LLMClient` (OpenAI and Anthropic wire formats), `Steward` (tool loop over the MCP tools, memory, daily budget), `Redactor`, `Keychain` |
| `Sources/MopsyPanel` | `mopsy panel`: a loopback-only HTTP server (`HTTPServer`), the API over the broker (`Panel`: token, Host and Origin checks; `snapshot()`, `perform()` and `answer()` for the tray and the desktop panel), the page (`PanelAssets`, `PanelScript`), `PanelDemo`, and `DesktopPanel` (finding `mopsy-desktop`, its command line, the lock that toggles it, placement by the tray icon) |
| `Sources/MopsyDBus` | a small D-Bus client in Swift, so the static Linux binary needs no libdbus: `Wire` (marshalling, bounds-checked parsing of untrusted bytes), `Message`, `Address`, `Objects` (exported objects with Properties, Introspectable and Peer), `Connection` (Unix socket, SASL EXTERNAL, replies by serial, signals) |
| `Sources/MopsyTray` | `mopsy tray`: `StatusNotifierItem`, `DBusMenu` (com.canonical.dbusmenu), `TrayMenu` (the menu built from `Panel.Snapshot`), `TrayIcon` (the icon, memory percent and pressure gauge drawn in code), `Tray` (registration with the watcher, refresh, clicks through the panel's broker), `FakeWatcher` (tests and CI) |
| `Sources/MopsyWin` | `mopsy tray` on Windows. Platform-neutral and tested everywhere: `FlyoutContent` (the flyout's sections from `Panel.Snapshot`), `FlyoutLayout` (where everything goes, hit testing, scrolling, Tab order), `FlyoutModel` (commands, the confirm step, servers), `Placement` (against the taskbar on any edge, or the overflow), `TrayModel` (icon pixels from `TrayIcon`, tooltip, the menu from `TrayMenu`, the command line). Windows-only: `WindowsTray` (Shell_NotifyIcon, menu, balloons, TaskbarCreated), `Flyout` (the popup window, input, drawing), `Instance` (single instance, detaching from the terminal) |
| `Sources/CMopsyWin` | Windows-only C++ behind a C header: Direct2D and DirectWrite drawing (DirectWrite has no C interface), DWM corners and dark frame, per-monitor DPI, the icon's DIB, the Run key |
| `Sources/mopsy` | CLI; `PluginCommands` handles `plugins`, `resources` and `act`; `PanelCommand`, `PanelDesktop` and `TrayCommand` the panel, the Linux app-menu entries and the tray; `WindowsTrayCommand` the Windows tray; `TrayDesktop` hands the Linux tray's left click to `mopsy-desktop` |
| `desktop/` | `mopsy-desktop`, a package of its own because it links GTK 4 (SwiftCrossUI 0.11.0 with its GTK backend), using the root package through the `MopsyPanelKit` product. `PanelSections` (what the window shows and asks, from `Panel.Snapshot` and `RemoteHub`; tested), `mopsy-desktop` (`PanelModel`, `PanelViews`, `Popup+Linux`: popup hints, placement, close on focus loss or Esc), `DesktopShim` (the GTK and X11 calls SwiftCrossUI doesn't make), `ci/` and `scripts/package.sh` (tarball and .deb) |
| `Tests/MopsyTests` | Swift Testing suites; `ReaperTests`, `HeavyJobTests` and `AppControlTests` start real throwaway processes |
| `scripts/` | `build-app.sh`, `install.sh`, `install-release.sh`, `regression.sh` (end-to-end with real orphan processes), `update-tap.sh`, `package-windows.sh`, `windows-tray-check.ps1` (CI: drives the Windows tray with real clicks and keys), and generators for the icon, terminal GIFs and social preview |
| `docs/releases/` | release notes, one file per version; the release workflow publishes `docs/releases/<version>.md` |

## Windows

The CLI, the MCP server, the assistant, `mopsy panel` and `mopsy tray` run on Windows x64; the menu bar app is macOS-only.
The same safety rules hold, with these differences:

- **Signals.** `kill(pid, 0)` checks that the process exists; SIGTERM sends WM_CLOSE to its visible windows, or ends
  it with TerminateProcess when it has none; SIGKILL is TerminateProcess; SIGSTOP and SIGCONT are NtSuspendProcess
  and NtResumeProcess. Each is still preceded by the pid + start-time check.
- **Owners.** A process is the user's when its token's user SID is the user's. SYSTEM, the service accounts, other
  users and anything whose token can't be read (protected or elevated processes) are display-only.
- **Command line, folder and environment.** For the user's own processes, the command line comes from
  NtQueryInformationProcess, and the working directory and environment from the process's PEB (ReadProcessMemory,
  the way psutil and Process Explorer read them, for 64-bit and 32-bit WOW64 processes alike). So agent markers,
  protect patterns on the folder and project names work as on macOS and Linux. Windows refuses this for elevated
  processes and other users'; those show none of it, and Mopsy never asks for more rights. Where stdout goes isn't
  read, so the "log still being written" check doesn't apply.
- **Leftovers.** Windows never reparents: a child keeps its dead parent's pid, which may later belong to a newer
  process. Mopsy files a process as an orphan when its parent is gone or started after it, then judges it as
  elsewhere. Two extra rules: a process with a window on screen, or with one in its tree, and anything under
  `%SystemRoot%` are never leftovers.
- **Memory.** Per process: private bytes. Swap: the commit charge beyond physical memory, against the commit limit.
  Pressure comes from the memory load percentage; there is no paging rate or load average.
- **Tray.** `mopsy tray` is a notification-area icon (Shell_NotifyIcon, version 4) owned by a hidden top-level window,
  which also hears TaskbarCreated when Explorer restarts. A left click opens a flyout drawn with Direct2D and
  DirectWrite; it reads and acts through `Panel` like the web page, only while it is open, and releases its Direct2D
  objects when it closes. A named mutex in the session's `Local\` namespace keeps one tray per user; a second
  `mopsy tray` asks the first to show its flyout. `--install` writes `"mopsy.exe" tray --no-open` to
  HKCU\Software\Microsoft\Windows\CurrentVersion\Run.
- **Not yet.** Docker Desktop (it uses the named pipe `\\.\pipe\docker_engine`), VMs and dev services, the
  Recycle Bin for disk caches (only caches with their own clean command are listed), and Linux-style desktop
  integration (`mopsy panel --install` isn't needed).
