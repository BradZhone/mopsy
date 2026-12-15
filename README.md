<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy logo">

# Mopsy

**Find out why your Mac is slow, and safely take the memory back.**<br>
Leftover dev servers, orphaned MCP servers, AI-agent background jobs, runaway tasks: seen, explained, swept.

**macOS** · **Linux** (command line, web panel, tray icon) · **Windows** (command line, web panel, tray icon)

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)](#quick-start)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="The Mopsy menu bar panel">

</div>

## Features

- **One free tool instead of three.** What you would piece together from Activity Monitor, iStat Menus and
  `kill -9`, in the menu bar. Unlike any of them, it knows about AI agents and containers.
- **Tells you why it's slow.** It shows the **paging rate**, which is what actually freezes a Mac when memory
  runs out, and names the running tasks causing it.
- **Knows your AI tools.** See every Claude Code, Codex, Gemini CLI, Cursor or ZCode session with its memory and
  MCP servers. Unload idle Ollama / LM Studio models in one click. Leftovers are traced back to the agent that
  started them.
- **Sweeps what nobody uses.** Dev servers, test runners, MCP servers and headless browsers whose parent has
  exited. Also AI-agent background tasks, stale app helpers and long-running `caffeinate`.
- **Pauses instead of kills.** Freeze a heavy build or indexer with one click and resume it later without
  losing progress.
- **Safe by design.** Dry run first. It checks each process's identity before every signal, keeps a journal you
  can restart from, and never touches system or other users' processes.
- **Talks to your agents (MCP).** `mopsy mcp` lets Claude Code, Codex or Cursor check memory headroom before heavy
  work, register what they run, and request cleanups. Anything beyond what you allow waits for your Approve in the
  menu bar; an agent can never confirm for you.
- **An assistant with your own model (optional).** Connect any OpenAI- or Anthropic-format API (or a local Ollama /
  LM Studio), then ask "why is my Mac slow?" in the panel or with `mopsy ask`. It acts within the same limits as
  agents and keeps nothing secret in plain text.
- **Built to extend.** Everything is a plugin behind one safety gate.

## Quick Start

```bash
# Homebrew
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy

# Or the install script (verifies the SHA-256 of the download)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash

# Linux: the same script installs the mopsy command (x86_64 or aarch64) into ~/.local/bin;
# --desktop adds mopsy-desktop, the panel window the tray icon opens (it asks when run in a terminal)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --desktop

# Or build from source (Swift command line tools only, no Xcode)
git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh
```

```bash
mopsy sweep          # dry run: what could be cleaned, and how much memory it holds
mopsy sweep --yes    # clean it, then print a one-line summary
mopsy history        # what was cleaned, and when
```

The menu bar app starts right after installing. Release builds are ad-hoc signed, not notarized. If macOS
blocks the first launch, open System Settings → Privacy & Security and click **Open Anyway**.

**With an AI agent:** connect Mopsy as an MCP server (`mopsy mcp config` prints the exact commands), e.g.

```bash
claude mcp add --scope user mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
codex mcp add mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
```

Then ask *"why is my Mac slow?"* or tell it to call `can_start` before big builds. Without MCP, agents can still use
the CLI; [llms.txt](llms.txt) tells them to stay read-only and ask you before cleaning anything.

**On Linux:** `mopsy tray` puts Mopsy in the system tray. The icon shows the memory in use as a percentage, coloured
by pressure (green, amber, red); hover it for swap and paging. Its menu does the everyday work directly: approve or
deny an agent's request (anything that can lose data opens the panel instead), clean up leftovers, and pause or resume
a running task.

With **mopsy-desktop** installed, a left click on the icon opens the panel as a native window by the icon, and a
right click opens the menu. The window has what the Mac panel has: memory, swap and paging with the diagnosis,
agents' requests to approve or deny, leftovers (one by one or all at once), running tasks to pause, resume or end,
apps by memory, AI sessions and local models, containers, developer caches, and your servers, each opened in place.
Anything above reversible asks you first, in the window, and approving a request that can lose data takes an explicit
confirmation. It follows the system's light or dark style, closes when you click elsewhere or press Esc, and keeps
nothing in memory once closed. Without mopsy-desktop, any click opens the menu and the full panel opens in the
browser.

```bash
mopsy tray                  # the tray icon; run it again to open the full panel
mopsy tray --install        # add Mopsy to the app menu (--autostart: start the tray at login)
mopsy tray --stop           # stop it
mopsy-desktop --demo        # the panel window on its own, with made-up data
```

Mopsy for Linux comes as two packages. `mopsy` is one static binary with no desktop libraries, so it also suits
servers. `mopsy-desktop` links GTK 4, so it is separate: `mopsy-desktop-<version>-linux-<arch>.tar.gz`, or a `.deb`
(`sudo apt install ./mopsy-desktop_<version>_amd64.deb` brings GTK 4 along). The install script's `--desktop` puts it
next to `mopsy`, adds Mopsy to the app menu and starts the tray at login. If GTK 4 is missing it prints the command
that installs it, and never installs it itself. `MOPSY_DESKTOP=off` keeps the menu and the web panel.

It needs a desktop with a StatusNotifierItem tray: KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar, and GNOME with
the "AppIndicator and KStatusNotifierItem Support" extension (Ubuntu ships it turned on). Without one, `mopsy tray`
says so, keeps notifications running, and shows the icon as soon as a tray appears. On X11 the panel window opens
right by the icon. On Wayland an app can't place its own windows, so the desktop decides (GNOME centres it), and
the window may not stay above others.

**Your servers, in one place:** add each machine once, then see them all side by side and act on any of them
(made-up demo data):

<img src="docs/images/web-servers.png" width="640" alt="The Mopsy panel's overview: this computer and three servers with memory, pressure, leftovers and waiting requests">

```bash
mopsy remote add gpu-box me@10.0.0.8   # a Host from ~/.ssh/config works too
mopsy remote install gpu-box           # if mopsy isn't on it yet (asks first)
mopsy remote                           # every machine, one line each
mopsy panel                            # the same overview in your browser; servers can be added there too
```

Mopsy uses your SSH config and keys and never asks for a password. On the server it runs `mopsy serve --stdio`
inside the SSH session: nothing listens on a port and there is no token to copy. The panel itself runs only on
127.0.0.1 with a token that is new on each start, so other programs and web pages can't use it.

**On Windows (x64):** download `mopsy-<version>-windows-x86_64.zip` from
[Releases](https://github.com/BradZhone/mopsy/releases/latest) (check it against the `.sha256` next to it), unzip it,
and add the `mopsy-<version>-windows-x86_64` folder to your `PATH` (`mopsy.exe` needs the DLLs beside it). Then, in
PowerShell or Windows Terminal:

```powershell
mopsy tray           # Mopsy in the notification area
mopsy tray --install # start it when you sign in (--uninstall removes that; --stop stops it)
mopsy panel          # the panel in your browser
mopsy sweep          # dry run, the same as on a Mac
mopsy mcp config     # connect Claude Code, Codex or Cursor
```

`mopsy tray` puts an icon in the notification area that shows the memory in use as a percentage, coloured by
pressure; hover it for the page file and paging. Click it for a flyout like Windows' own volume and network flyouts:
memory, page file and CPU, what is slowing the PC down, agents' requests to approve or deny, leftovers to end one by
one or all at once, running tasks to pause or resume, apps by memory, AI sessions and local models, developer caches,
and your servers. Anything that can be restarted or lose data asks once more in place before it runs. Right-click
the icon for a menu with the everyday actions, and Mopsy shows a notification when an agent asks for approval. It is
drawn with Direct2D, needs nothing installed, and frees the flyout's drawing resources while it is closed.

Settings live in `%APPDATA%\Mopsy`, the journal in `%LOCALAPPDATA%\Mopsy\Logs`. Leftovers are traced to the agent
that started them as on a Mac, except for processes running as administrator, which Windows doesn't let Mopsy read;
the other differences are listed under [Windows](docs/ARCHITECTURE.md#windows).

## Safety

| | |
| --- | --- |
| **Dry run first** | `mopsy sweep` only lists. Nothing is ended until you add `--yes` or click Clean in the panel. |
| **No pid mix-ups** | Every signal targets a `pid + start time` identity, re-checked right before sending. A recycled pid is never hit. |
| **Whole trees, caught** | Process trees are frozen, re-scanned, asked to exit (SIGTERM), and only then force-ended. Children forked during the grace period are caught too. |
| **In use means hands off** | Open connections, CPU activity, recent log writes or a fresh start keep a process out of cleanup. |
| **Never touched** | tmux and screen sessions, launchd services, apps you have open, your protect patterns, and root or other users' processes. |
| **Automation is opt-in** | Rules default to *ask*. *Auto* rules start in shadow mode, act only on the highest-confidence findings, and are rate-limited. |
| **One gate for everything** | Panel, CLI and AI agents all go through the same `ActionBroker`. Agents can't confirm on your behalf. |
| **Journal** | Every action is logged to `~/Library/Logs/Mopsy/journal.jsonl` (owner-only). Leftovers can be restarted from history. |

## Features in Detail

**Sweep leftovers** (made-up demo data):

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: a dry run listing four leftover processes, then cleaning them">

**See every resource and act on it through the safety gate:**

```bash
mopsy resources --json            # leftovers, running tasks, apps, containers, with actions and risk tiers
mopsy act <resource-id> end --yes # the same checks as the panel
mopsy plugins                     # installed plugins and the capabilities they declare
mopsy docker                      # containers: memory, CPU, idle state, x86 emulation
mopsy status                      # memory, swap, paging and the biggest users
mopsy config                      # settings from the command line, e.g. mopsy config assistant.daily-tokens 2m
mopsy update                      # update to the latest release (Homebrew: brew upgrade --cask mopsy)
mopsy                             # in a terminal: a small menu of the above
```

**In the menu bar:**
- Memory, swap, CPU and paging at a glance, with history.
- "Who uses memory", grouped per app, with *Quit* and a separately confirmed *Force quit*.
- Running tasks that slow the Mac down, with *Pause*, *Resume* and *End*.
- Docker / OrbStack compose projects, with idle detection; stopping is always manual.
- Developer caches on disk (npm, pnpm, pip, Homebrew, Xcode, Gradle, stale `node_modules`…), cleaned with each tool's
  own command or moved to the Trash. For whole-disk cleanup we recommend [Mole](https://github.com/tw93/Mole).
- Dev services and VMs: Homebrew services, simulators, Android emulators, Gradle daemons, and machines in Colima,
  Podman, Lima, minikube, k3d, UTM, Tart and Parallels.
- Notifications when memory is about to run out or a process keeps growing.

> In 10 languages: English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português and Русский. Mopsy follows
> your system language; change it in Settings → General, with `mopsy config language ja`, or per run with `mopsy --lang ja`.

## Roadmap

- **Windows**: Docker Desktop (it uses a named pipe) and cleaning disk caches into the Recycle Bin.
- **Signed and notarized builds** once there is an Apple Developer account, then in-place updates.

Ideas and votes are welcome in [Discussions](https://github.com/BradZhone/mopsy/discussions).

## Contributing

Plugins are the easiest way in: a JSON pack or a small script in any language is enough, no rebuild needed.
[docs/PLUGINS.md](docs/PLUGINS.md) walks through all three kinds, and
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) shows how the pieces fit. Please read
[CONTRIBUTING.md](CONTRIBUTING.md) and the [Code of Conduct](CODE_OF_CONDUCT.md). Report security issues
privately as described in [SECURITY.md](SECURITY.md).

## Support

If Mopsy found something your Mac was hiding, a ⭐ helps others find it. A screenshot of your
`mopsy sweep` result helps even more.

## License

[MIT](LICENSE). The name and logo identify official builds; see [TRADEMARK.md](TRADEMARK.md).
