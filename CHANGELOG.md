# Changelog

All notable user-visible changes are recorded here. Versions are also stored in `VERSION` and embedded in the app bundle at build time.

## [Unreleased]

- **Mopsy coordinates AI agents.** Each agent session is known by its own process, so the steward can talk to it.
  For Claude Code and Codex, `mopsy mcp install` also adds Mopsy's hooks: a build, test run, bundler, container or
  local model started while memory is nearly gone is let through with a warning, held back with the reason, or given
  room first, as set in Settings → AI or `mopsy config steward.mode remind|hold|free` (default hold). Making room
  stays within what agents may do. A held-back agent hears when there is room again, with its next hook or Mopsy
  call, or at once over a Claude Code channel. You (Agent coordination in the assistant window,
  `mopsy steward tell`) and the assistant (`message_agent`) can leave a session a message. `mopsy steward` and the
  assistant window list the sessions and what the steward did. `mopsy hook remove` takes the hooks out.

- **The assistant is a conversation now.** On a Mac it has its own window (ask in the panel, or click the chat icon):
  conversations are kept and a follow-up has the context, the answer streams in with what it is looking at, and what
  it recommends comes as buttons (Pause, End, Unload…) that run only when you press them, with the panel's usual
  confirmation. It suggests rather than acts unless you ask it to. `mopsy ask` on its own is an interactive chat in
  the terminal (`/do N` runs a suggestion), and `mopsy ask -c` continues the last conversation.
- The assistant answers sooner: it starts from a briefing of the machine collected in one go (skipping the slow
  container, disk, VM and service checks, which it asks for when they matter), so most questions need no tool round,
  and it streams the reply (OpenAI and Anthropic formats; gateways that don't stream still work).
- **The assistant's API key no longer asks for your login password.** Mopsy keeps it itself, on every system, in an
  owner-only file encrypted with a key derived from this computer's id, so a copy can't be opened on another computer.
  On a Mac, enter the key once more after updating (Settings → AI, or `mopsy ask --set-key`); the old Keychain item
  can be deleted in Keychain Access, Mopsy no longer uses it. On Linux and Windows the key saved before is encrypted
  on first use, nothing to do (on Linux it moves from `~/.config/mopsy` to Mopsy's data folder).

## [1.5.1] - 2026-12-16

- Linux: the desktop panel shows what the tray collected a moment ago as soon as it opens, instead of waiting a few
  seconds for its own first scan (which then replaces it).
- Linux desktops: leftovers adopted by the user's `systemd --user` (what a closed terminal or editor leaves behind)
  are now found; before, only those under pid 1 were. Processes in systemd services are never leftovers, like
  launchd jobs on a Mac.
- Linux and Windows no longer mention launchd or the Mac in findings, `mopsy` output, MCP replies and the assistant;
  `mopsy mcp config` and `mopsy ask` point to `mopsy config` there.
- **Windows: install by double-clicking, or with one line.** Double-clicking `mopsy.exe` (it used to flash a console
  and close) now asks once and installs Mopsy for you: into `%LOCALAPPDATA%\Programs\Mopsy`, on your PATH, in the Start
  menu, in the notification area now and at every sign-in; no administrator rights. In PowerShell,
  `irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex` does the same with the
  latest release after checking its SHA-256, and also updates. `mopsy remove --yes` undoes it.
- **`mopsy mcp install`** adds Mopsy to the agents on this computer (Claude Code, Codex, Cursor, Windsurf, Gemini CLI,
  ZCode): their own `mcp add` command where they have one, otherwise one entry in their settings file, after a backup.
  `mopsy mcp prompt`, Settings → AI and the README give a sentence to send your AI so it sets itself up.
- Docs: the README describes all three systems (what each gets, how to install and try it), and how leftovers are
  judged moved to docs/ARCHITECTURE.md. CONTRIBUTING.md has the release cadence.

## [1.5.0] - 2026-12-15

- **Native panels on Linux and Windows.** Click the tray icon and a native panel opens next to it, as on the Mac:
  memory, swap and paging with the diagnosis, agents' requests, what can be cleaned, running tasks, apps, AI tools,
  dev services, caches and your servers, each with its actions. No browser.
  - **Windows:** a Win32 + Direct2D flyout inside mopsy.exe. The icon shows memory use; right-click for a native menu.
    Nothing extra to install; about 20 MB idle, 44 MB while open. `mopsy tray --install` starts it at sign-in.
  - **Linux:** `mopsy-desktop`, a GTK 4 window the tray opens on a left click and closes when it loses focus, so it
    uses no memory between clicks. A separate package (`mopsy-desktop-<version>-linux-*.tar.gz` and a `.deb`) next to
    the self-contained `mopsy`; the installer adds it with `--desktop` (or asks, in a desktop session).
- **10 languages:** English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português (Brasil) and Русский,
  in the app, the CLI, the tray menus, notifications, the web panel and the README. Mopsy follows the system language
  (macOS and Windows preferred languages; `LANGUAGE`, `LC_*` and `LANG` on Linux) and can be set in Settings → General,
  with `mopsy config language ja`, or per run with `--lang`. The assistant replies in it too.
- The installer speaks the system language as well (`MOPSY_LANG=ja` picks one), and on other systems than macOS and
  Linux it points to the Windows download.
- **Settings, reorganized** (Mac): General (language, open at login, menu bar, updates, files) · Rules (now with the
  scan interval) · Protected · Alerts (every notification in one place) · Plugins (a plugin's options sit under it;
  the containers switch no longer appears twice) · AI (agent permissions and MCP setup, then the built-in assistant)
  · Servers (new: add, check, install on and remove servers without the terminal) · History. The gear in the panel
  reopens the tab you last used.
- The menu bar panel shows what can be cleaned right after "why it's slow" and running tasks, above the longer lists.
- Fix: the containers plugin was listed twice in Settings → Plugins.

- **Fix: spared processes could be hung up.** When Mopsy ended a process tree but left a subtree running (a dev server
  inside an agent's session), the kernel could send that subtree SIGHUP: if the tree's root exited while another
  member was still frozen, its process group was orphaned with a stopped member. The root is now resumed and ended
  last. Found through an intermittent CI failure.
- Windows: settings and shared files are written with a few retries, because an antivirus scanner or the indexer
  can hold a just-written file open for a moment.

## [1.4.0] - 2026-12-15

- **Assistant budget:** the daily token limit now defaults to 500k (was 200k) and can be set to no limit. On the Mac,
  Settings → Assistant offers 100k to 10M or no limit; any value works from the command line.
- **`mopsy config`** shows and changes settings without the Settings window (Linux, Windows, SSH, scripts): the
  assistant (on/off, format, base URL, model, daily tokens), agent permissions, language and update checks. Values
  are validated before anything is written.
- The menu bar app picks up settings changed outside it (`mopsy config`, a hand edit) instead of overwriting them.
- Opening Settings → Assistant no longer reads the API key itself, so it doesn't raise a Keychain prompt after an update.
- **`mopsy remote`: other machines over SSH.** `mopsy remote add gpu-box me@10.0.0.8` once, then `mopsy remote`
  shows every machine's memory, pressure, leftovers and waiting requests side by side; `mopsy remote NAME resources`
  and `mopsy remote NAME act ID ACTION` work as locally, with the same confirmations. It uses your ssh config and
  keys, opens no port on the server and needs no token: the other side runs `mopsy serve --stdio` inside the SSH
  session. `mopsy remote install NAME` installs mopsy there with the release installer, after asking.
- **One panel for every machine.** `mopsy panel` shows this computer and every server from `mopsy remote` side by
  side (memory, pressure, leftovers, waiting requests), and opens any of them with the same actions and
  confirmations. Servers can be added, installed and removed from the page. Calls go through each server's SSH
  session; nothing listens on the servers.
- **Servers in the Mac menu bar panel.** The servers from `mopsy remote` get their own section: each one's memory,
  pressure, leftovers and waiting requests, opened in place to approve, deny or clean, with the usual confirmations.
- **Linux tray icon (`mopsy tray`).** The icon shows memory use as a number, coloured by pressure (GNOME's
  AppIndicator extension also shows it as a label), with memory, swap and paging in the tooltip. Its menu approves
  or denies agents' requests, cleans leftovers and pauses or resumes running tasks directly. It speaks the
  StatusNotifierItem protocol over D-Bus itself, so the binary stays self-contained.
- **Windows: environment and working folder.** Mopsy now reads both for your own processes (64- and 32-bit) from
  the process's memory, the way Process Explorer does, so leftovers are traced to the agent session that started
  them, project names show, and protect patterns match folders, as on the Mac and Linux. Elevated and other users'
  processes stay unread.
- `MOPSY_HOME` keeps settings and logs in a folder of its own, for trying things out and tests.

## [1.3.0] - 2026-12-15

- **Windows (x64).** The `mopsy` command, its MCP server, the assistant and `mopsy panel` run on Windows. The
  kernel reads the process table (Toolhelp, process times as identities, private bytes, token owners), memory and
  commit charge, CPU and TCP sockets (`GetExtendedTcpTable`). Ending sends WM_CLOSE to a process's windows first and
  then terminates it; pausing suspends it. Every signal still re-checks pid + start time, and other users' and
  SYSTEM processes stay display-only.
- Windows never reparents, so a process whose parent is gone is treated as orphaned. Anything under `%SystemRoot%`
  or with a visible window in its tree is never a leftover.
- Plugins on Windows: leftovers, running tasks, apps, AI agent sessions, local models, developer caches, packs and
  external plugins. Docker, VMs and dev services are not there yet.
- Releases ship `mopsy-<version>-windows-x86_64.zip` (mopsy.exe with its runtime DLLs); CI builds, tests and
  smoke-tests on `windows-latest`.
- The local-models probe now has a hard timeout everywhere, so an unreachable model server can't stall a scan.

## [1.2.0] - 2026-12-15

- **`mopsy panel`: the panel in a browser.** Memory, swap and paging with the same diagnosis as the menu bar,
  agents' requests waiting for approval, and every plugin's resources with their actions (pause, end, unload, stop,
  clean), all through the same `ActionBroker` and confirmations. Made for Linux desktops and for machines reached
  over SSH (`ssh -L` the port, open it locally); it works on a Mac too.
- Locked to the user who started it: it listens on 127.0.0.1 only, every API call needs a token that is new on
  each start, the Host header must be the loopback address (no DNS rebinding), cross-origin requests and non-JSON
  posts are refused, and the page ships a strict Content Security Policy. The browser is opened through an
  owner-only file, so the token never appears in another process's arguments.
- **Linux desktop:** `mopsy panel --install` adds Mopsy to the app menu; `--autostart` also starts the panel at
  login, where it sends a desktop notification (`notify-send`) when an agent asks for approval. `--stop` and
  `--uninstall` undo it. Running `mopsy panel` again reopens the panel already running.
- `mopsy panel --demo` shows made-up data, for screenshots.
- On Linux the memory warning names the OOM killer instead of macOS's Force Quit window.

## [1.1.1] - 2026-12-15

- **Assistant: company gateways.** An Anthropic-format base URL that already ends in its own version (`…/v2`, not
  just `/v1`) gets `/messages` appended instead of `/v1/messages`. Plain-http endpoints now work in the app too;
  Settings warns when the key would cross the network unencrypted (anything but localhost).
- **`mopsy ask --set-key`** stores the API key from stdin (hidden when typed), so it never appears in shell history
  or `ps`. `mopsy ask` says when it is waiting on a Keychain prompt instead of seeming to hang.
- The assistant's default daily budget is 200k tokens (was 50k, which covered only two or three questions with
  tool calls). Existing settings keep their value.
- Repository layout: release notes moved to `docs/releases/<version>.md`; the `SweepCore` and `SweepPlugins`
  modules are now `MopsyCore` and `MopsyPlugins` (Swift plugins written against the old names need the new
  imports), and the test target is `MopsyTests`.

## [1.1.0] - 2026-12-15

- **Linux.** The `mopsy` command, its MCP server and the assistant now run on Linux (x86_64 and aarch64), built on
  a /proc kernel: process table, identities from `/proc/<pid>/stat` start times, memory (RSS + swap), paging from
  `/proc/vmstat`, memory pressure from PSI, TCP sockets from `/proc/net/tcp`. Leftovers, running tasks, AI agent
  sessions, local models, containers, developer caches and plugins work there too; data lives under XDG paths
  (`~/.local/share/mopsy`, `~/.local/state/mopsy`) and the Trash is the freedesktop one.
- Install on Linux with the same script (`curl … install-release.sh | bash`), which now fetches a self-contained
  `mopsy-<version>-linux-<arch>.tar.gz` and checks its SHA-256.
- CI builds, tests and smoke-tests the CLI on Linux for every push; releases ship Linux builds alongside the Mac app.

## [1.0.0] - 2026-12-15

Mopsy 1.0: everything planned for the Mac is in.

- The app checks once a day whether a newer release exists (one request to the GitHub API, nothing about the Mac
  is sent) and shows it in the panel footer with a link to what's new. Turn it off in Settings → General.
- What 1.0 includes, at a glance: why-it's-slow diagnostics (paging, heavy tasks, per-app memory), leftover cleanup
  with an identity-checked kernel, AI tools (agent sessions, local models), containers, VMs and dev services,
  developer caches, an MCP server with menu bar approvals, an optional assistant on your own model, plugins as
  Swift, JSON packs or external executables, English and Chinese.

## [0.15.0] - 2026-12-15

- **Plugins without recompiling.** Put files in `~/Library/Application Support/Mopsy/plugins/`:
  - **JSON packs** recognize your own processes by command line (and optionally a port) and offer a manual Stop.
    They can't run commands, read files or use the network.
  - **External plugins** in any language: an executable `*.plugin` that answers `describe` / `collect` / `perform`
    as JSON-RPC over stdio. Mopsy pins the identity of any pid it reports before offering Stop, and times out a
    plugin that hangs.
- `mopsy plugins` shows packs and external plugins with any load errors; their resources appear in the panel.
- docs/PLUGINS.md covers all three plugin kinds.

## [0.14.0] - 2026-12-15

- **Built-in assistant (optional).** Bring your own model: an OpenAI-format endpoint (OpenAI, OpenRouter, DeepSeek,
  company gateways, local Ollama / LM Studio) or an Anthropic-format one. Settings → Assistant has presets, a
  Keychain-stored key, a connection test, a daily token budget, standing instructions and the list of things it
  remembers (each deletable).
- It works through the same tools as MCP agents and acts as an agent: only within "AI agent permissions"; anything
  more is a request you approve in the menu bar.
- Ask it in the panel ("Ask Mopsy") or with `mopsy ask "…"`. Optionally, when memory runs critically low it looks,
  does what it may, and notifies you what it did.
- Before anything is sent, home folder paths, user names, tokens, keys and e-mail addresses are removed.

## [0.13.0] - 2026-12-15

- **Developer caches on disk.** The `disk` plugin, a panel section (shown once there is 1 GB or more) and
  `mopsy disk` list rebuildable caches with their size:
  - cleaned with each tool's own command: npm, pnpm, Yarn, Bun, pip, uv, Homebrew, Go, SwiftPM, CocoaPods;
  - moved to the Trash: Xcode DerivedData, device support files, simulator caches, Gradle caches, and
    `node_modules` / `target` / `.build` / `.venv` in projects untouched for 30 days.
  Always manual; nothing is deleted outright; sizes are measured in the background at most every ten minutes.

## [0.12.0] - 2026-12-15

- **Welcome window** on first launch: pick Everyday, Developer or AI-heavy (which sections show, and whether
  agent leftovers are cleaned automatically), and whether to open at login. Existing installs skip it.
- **`mopsy status`**: memory, swap, paging and the biggest users in one glance.
- **`mopsy update [--check]`** and **`mopsy remove --yes`** use the installer bundled in the app; Homebrew installs
  are pointed to `brew upgrade` / `brew uninstall`.
- Bare **`mopsy`** in a terminal opens a small menu; piped or run by an agent it prints the listing as before.
- Release lookups use the GitHub API, which works on networks that block github.com redirects.

## [0.11.0] - 2026-12-15

- **Dev services and VMs.** A new panel section and two plugins:
  - `vms`: running machines in Colima, Podman, Lima, minikube, k3d, UTM, Tart and Parallels, with Stop (and
    Suspend / Pause where the tool supports it), through each tool's own CLI.
  - `dev-services`: running Homebrew services with their memory, booted iOS simulators, Android emulators, and
    Gradle / Kotlin daemons, with Stop.
  Stopping is always manual; listings are cached for 30 s and only read while the panel is open.
- **Orphaned language servers** (rust-analyzer, gopls, tsserver, sourcekit-lsp…) left behind by a crashed or closed
  editor are a new leftover rule.
- The release workflow now installs, runs and uninstalls the built app on the clean runner before publishing.

## [0.10.0] - 2026-12-15

- **MCP server.** `mopsy mcp` speaks the Model Context Protocol over stdio, so Claude Code, Codex, Cursor and other
  agents can call `status`, `list_resources`, `explain`, `can_start` (memory headroom before heavy work),
  `register_task` / `heartbeat` / `release_task`, `request_action` and `get_request`. `mopsy mcp config` prints the
  setup commands; Settings → Plugins has them with Copy buttons.
- **Approvals in the menu bar.** Actions beyond what agents are allowed to do become requests: a notification, then
  Approve / Deny in the panel. An agent can never confirm on the user's behalf.
- Tasks agents register show up under AI tools, with their expected memory and priority.

## [0.9.0] - 2026-12-15

- **ProcSweep is now Mopsy.** The app is `Mopsy.app`, the command is `mopsy`, the plugin API module is `MopsyKit`.
  Settings, history and the login item move to the new names automatically on first launch.
- **English.** The menu bar app, notifications and the CLI now speak English as well as Chinese. Mopsy follows the
  macOS language; change it in Settings → General, per run with `mopsy --lang en|zh`, or with `MOPSY_LANG`.
- New app icon: a grid of process cells with one lane swept clean by a glowing mint blade; the amber cell is the next leftover.
- README visuals use made-up demo data only: an animated `mopsy sweep` GIF, English and Chinese panels, and a
  1280×640 social preview (`scripts/make-terminal-shot.swift`, `scripts/make-social.swift`).
- `--json` reports memory pressure as a stable `normal` / `warning` / `critical`.

## [0.8.0] - 2026-12-14

- **AI tools.** A new 「AI 工具」 section lists running agent sessions (Claude Code, Codex, Gemini CLI, Cursor,
  Copilot, opencode, Amp, ZCode and more) with their memory and how many MCP servers each runs, plus models
  loaded in Ollama and LM Studio (one-click unload) and llama.cpp / MLX / vLLM / Jan servers.
- Leftovers started by any recognized agent are traced to it, not just ZCode's. While that agent is still running,
  automation waits for the idle period; once it has exited, the leftover says so.
- Pause and resume go through the plugin system and a shared store, so a task paused from the CLI
  (`procsweep act jobs:… pause`) is also resumed when the app quits or starts.
- Settings → 插件: turn plugins on or off, see the capabilities each declares, and choose what AI agents may do
  without asking (for the upcoming MCP server and steward).
- `--snapshot DIR --demo` renders the UI from made-up data; README screenshots now use it.

- Plugin architecture: new `ProcSweepKit` module with resources, actions, risk tiers, capabilities, a plugin
  registry and an `ActionBroker` that every action goes through. Existing features are now built-in plugins
  (`leftovers`, `jobs`, `apps`, `containers`); behavior is unchanged.
- The menu bar app cleans leftovers, quits apps and ends running tasks through the broker. Ending a running
  task is now recorded in the history.
- New CLI commands: `procsweep plugins`, `procsweep resources [--json]`, `procsweep act ID ACTION [--yes]`.
- New settings keys: `disabledPlugins`, `agentAutonomy` (for the upcoming MCP server and steward).
- `psw` short command, `psw sweep` (dry run by default, `--yes` to clean, ends with a one-line summary),
  `psw history` and `psw --version`.
- `scripts/install-release.sh`: install a release without compiling, with SHA-256 verification,
  `--version`, `--prefix`, `--uninstall`.
- Plugin manifests declare the platforms they run on, ahead of Linux and Windows support.
- English README is now the main page (`README.zh-CN.md` for Chinese); added `llms.txt` for AI agents,
  TRADEMARK.md, CODEOWNERS, Dependabot for workflow actions and a gitleaks secret scan.
- Docs: architecture overview, plugin guide, code of conduct, PR template, release workflow. Planning and
  research documents moved out of the repository.

## [0.7.0] - 2026-11-13

- Replaced the generic app icon with the ProcSweep sweep-signal mark: scan ring, live memory waveform, and sweeping status arc.
- Added a reproducible icon build step so app bundles always use the current icon source.
- Added MIT licensing, contribution guidelines, security policy, and release metadata for future open-source distribution.
- Added the logo as a documented PNG asset.

## [0.6.0] - 2026-11-13

- Added expandable controls for programs in “谁在占内存”.
- Added graceful exit and separately confirmed force termination, with PID + start-time validation.
- Kept root and other-user processes display-only.
- Added journal entries for graceful exit, force termination, and failed termination.
- Hardened adopted-child cleanup without crossing spared subtrees.

## [0.5.0] - 2026-11-02

- Added paging-rate diagnostics and the “正在拖慢电脑的任务” section.
- Added pause, resume, and explicit end actions for running user tasks.
- Protected tmux and other terminal multiplexer sessions from leftover classification.

## [0.4.0] - 2026-11-02

- Fixed automatic cleanup being suppressed by long-lived Agent host sessions.
- Added memory-exhaustion warnings and large-process visibility for other users.
- Added clearer per-finding automation status.

## [0.3.0] - 2026-10-30

- Added Docker, OrbStack, and Colima container visibility, idle detection, and manual project stop/restart.

## [0.2.0] - 2026-10-30

- Added settings, history, login launch, notifications, growth alerts, and the four rule modes.

## [0.1.0] - 2026-10-30

- Initial menu-bar app, CLI, scanner, safe process-tree reaper, and test suite.
