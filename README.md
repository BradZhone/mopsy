<div align="center">

<img src="docs/images/mopsy-logo.png" width="120" alt="Mopsy logo">

# Mopsy

**Find out why your computer is slow, and safely take the memory back.**<br>
Leftover dev servers, orphaned MCP servers, AI-agent background jobs, runaway tasks: seen, explained, swept.

**macOS** menu bar app · **Linux** tray icon and panel window · **Windows** tray icon and flyout · one `mopsy` command
on all three, servers included

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Français](README.fr.md) · [Deutsch](README.de.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md)

[![CI](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml/badge.svg)](https://github.com/BradZhone/mopsy/actions/workflows/macos.yml)
[![Release](https://img.shields.io/github/v/release/BradZhone/mopsy?color=0aa)](https://github.com/BradZhone/mopsy/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)
[![Platforms](https://img.shields.io/badge/macOS%2013%2B%20%C2%B7%20Linux%20%C2%B7%20Windows-black)](#install)
[![Stars](https://img.shields.io/github/stars/BradZhone/mopsy?style=social)](https://github.com/BradZhone/mopsy)

<img src="docs/images/panel.png" width="440" alt="The Mopsy panel in the macOS menu bar">

</div>

## Features

- **One free tool instead of three.** What you would piece together from a task manager, a resource monitor and
  `kill -9`, one click from the menu bar or tray. Unlike any of them, it knows about AI agents and containers.
- **Tells you why it's slow.** It shows the **paging rate**, which is what actually freezes a computer when memory
  runs out, and names the running tasks causing it.
- **Knows your AI tools.** See every Claude Code, Codex, Gemini CLI, Cursor or ZCode session with its memory and
  MCP servers. Unload idle Ollama / LM Studio models in one click. Leftovers are traced back to the agent that
  started them.
- **Sweeps what nobody uses.** Dev servers, test runners, MCP servers and headless browsers whose parent has
  exited. Also AI-agent background tasks, stale app helpers and, on a Mac, long-running `caffeinate`.
- **Pauses instead of kills.** Freeze a heavy build or indexer with one click and resume it later without
  losing progress.
- **Safe by design.** Dry run first. It checks each process's identity before every signal, keeps a journal you
  can restart from, and never touches system or other users' processes.
- **All your servers on one page.** Add a machine once over SSH, then see every machine side by side and act on any
  of them. No port to open, no token to copy.
- **Talks to your agents (MCP).** `mopsy mcp` lets Claude Code, Codex or Cursor check memory headroom before heavy
  work, register what they run, and request cleanups. Anything beyond what you allow waits for your Approve in
  Mopsy's panel; an agent can never confirm for you.
- **An assistant with your own model (optional).** Connect any OpenAI- or Anthropic-format API (or a local Ollama /
  LM Studio), then ask "why is it slow?" with `mopsy ask` or in the Mac panel. It acts within the same limits as
  agents and keeps nothing secret in plain text.
- **In 10 languages**, following your system language. **Built to extend:** everything is a plugin behind one
  safety gate.

## What you get on each system

| | macOS 13+ | Linux (x86_64, aarch64) | Windows (x64) |
| --- | --- | --- | --- |
| Panel | menu bar app | tray icon + `mopsy-desktop` window | tray icon + flyout |
| Leftovers, running tasks, apps by memory, AI sessions, local models | ✓ | ✓ | ✓ |
| Paging rate and "what's slowing it down" | ✓ | ✓ | memory load (no paging rate) |
| Containers (Docker, OrbStack, Colima) | ✓ | ✓ | not yet |
| VMs and dev services (Homebrew services, simulators…) | ✓ | – | – |
| Developer caches | ✓ | ✓ | only those with their own clean command |
| Settings | Settings window or `mopsy config` | `mopsy config` | `mopsy config` |
| Built-in assistant | panel and `mopsy ask` | `mopsy ask` | `mopsy ask` |
| CLI, MCP server, servers over SSH, web panel | ✓ | ✓ | ✓ |

## Install

**macOS**

```bash
brew tap bradzhone/tap && brew trust bradzhone/tap
brew install --cask mopsy
# or the install script (verifies the SHA-256 of the download)
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
```

The menu bar app starts right after installing, and `mopsy` is linked into `~/.local/bin`. Release builds are ad-hoc
signed, not notarized. If macOS blocks the first launch, open System Settings → Privacy & Security and click
**Open Anyway**.

**Linux**

```bash
# the mopsy command into ~/.local/bin; --desktop adds mopsy-desktop (the panel window), the app menu entry
# and starting the tray at login. Run in a terminal without it, the script asks.
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash -s -- --desktop
```

On a server, leave out `--desktop`: `mopsy` is one static binary with no desktop libraries. `mopsy-desktop` links
GTK 4, so it comes separately, as `mopsy-desktop-<version>-linux-<arch>.tar.gz` or a `.deb`
(`sudo apt install ./mopsy-desktop_<version>_amd64.deb` brings GTK 4 along). If GTK 4 is missing, the script prints
the command that installs it and never installs it itself.

**Windows (x64)**

```powershell
# in PowerShell: downloads the latest release, checks its SHA-256, installs it for you (no administrator rights)
irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex
```

Or download `mopsy-<version>-windows-x86_64.zip` from [Releases](https://github.com/BradZhone/mopsy/releases/latest),
unzip it and double-click `mopsy.exe`. Either way Mopsy goes to `%LOCALAPPDATA%\Programs\Mopsy`, on your `PATH`, into
the Start menu, and into the notification area now and at every sign-in. `mopsy remove --yes` undoes it all.

**From source:** on a Mac (Swift command line tools only, no Xcode)
`git clone https://github.com/BradZhone/mopsy && cd mopsy && ./scripts/install.sh`; on Linux with Swift 6.1,
`swift build -c release --product mopsy` and copy `.build/release/mopsy` onto your `PATH` (the panel window: see
[CONTRIBUTING.md](CONTRIBUTING.md#the-linux-desktop-panel-desktop)).

## Try it

```bash
mopsy sweep          # dry run: what could be cleaned, and how much memory it holds
mopsy sweep --yes    # clean it, then print a one-line summary
mopsy history        # what was cleaned, and when
mopsy status         # memory, swap, paging and the biggest users
mopsy                # in a terminal: a small menu of everything
```

Then open the panel: click Mopsy in the menu bar (Mac) or the tray icon (Linux and Windows). Every panel shows
memory, swap and paging with a diagnosis, agents' requests to approve or deny, leftovers to clean one by one or all at
once, running tasks to pause, resume or end, apps by memory, AI sessions and local models, containers, developer
caches and your servers. Anything above reversible asks you first.

To look around with made-up data first: `mopsy panel --demo` (any system, in the browser), `mopsy-desktop --demo` on
Linux, `mopsy tray --demo` on Windows.

<img src="docs/images/mopsy-sweep.gif" width="640" alt="mopsy sweep: a dry run listing four leftover processes, then cleaning them (made-up demo data)">

## On a Mac

Mopsy lives in the menu bar. It can show memory only, or swap and CPU too, in a compact two-line style that fits
next to a MacBook's notch:

<img src="docs/images/menubar.png" width="320" alt="The menu bar icon's styles: memory only, or memory, swap and CPU on two lines">

The gear in the panel opens Settings: General, Rules, Protected, Alerts, Plugins, AI,
Servers and History. Starting at login is in General.

- **Can't see the icon?** With many menu bar icons, macOS hides the ones that don't fit beside the notch. Open
  Mopsy again (Spotlight, or double-click it in Finder) and it shows the same panel in a window, with ways to make
  room. Once the icon shows, ⌘-drag it to where you want it.
- Notifications are optional: without them, the ⚠ count in the menu bar still shows what needs attention.

## On Linux

`mopsy tray` puts Mopsy in the system tray. The icon shows the memory in use as a percentage, coloured by pressure
(green, amber, red); hover it for swap and paging. A left click opens the panel as a native window next to the icon.
It follows the light or dark style, closes when you click elsewhere or press Esc, and keeps nothing in memory once
closed. A right click opens a menu for the everyday work: approve or deny an agent's request, clean up leftovers,
pause or resume a running task. Without mopsy-desktop, any click opens the menu and the full panel opens in the
browser.

```bash
mopsy tray                  # the tray icon; run it again to open the full panel
mopsy tray --install        # add Mopsy to the app menu (--autostart: start the tray at login)
mopsy tray --stop           # stop it
mopsy config                # every setting: language, agent permissions, assistant, …
```

It needs a desktop with a StatusNotifierItem tray: KDE Plasma, XFCE, Cinnamon, Budgie, LXQt, waybar, and GNOME with
the "AppIndicator and KStatusNotifierItem Support" extension (Ubuntu ships it turned on). Without one, `mopsy tray`
says so, keeps notifications running, and shows the icon as soon as a tray appears. On X11 the panel window opens
right by the icon. On Wayland an app can't place its own windows, so the desktop decides (GNOME centres it), and the
window may not stay above others. `MOPSY_DESKTOP=off` keeps the menu and the web panel.

Settings live in `~/.local/share/mopsy`, the journal in `~/.local/state/mopsy` (or under `XDG_DATA_HOME` and
`XDG_STATE_HOME`). Disk caches go to the freedesktop Trash.

## On Windows

`mopsy tray` puts an icon in the notification area that shows the memory in use as a percentage, coloured by
pressure; hover it for the page file and paging. Click it for a flyout like Windows' own volume and network flyouts,
with the same sections as the other panels. Anything that can be restarted or lose data asks once more in place
before it runs. Right-click the icon for a menu with the everyday actions; Mopsy shows a notification when an agent
asks for approval. It is drawn with Direct2D, needs nothing installed, and frees the flyout's drawing resources while
it is closed.

```powershell
mopsy tray --install # start it when you sign in (--uninstall removes that; --stop stops it)
mopsy sweep          # dry run, as everywhere
mopsy mcp config     # connect Claude Code, Codex or Cursor
```

Settings live in `%APPDATA%\Mopsy`, the journal in `%LOCALAPPDATA%\Mopsy\Logs`. Leftovers are traced to the agent
that started them, except for processes running as administrator, which Windows doesn't let Mopsy read. The other
differences are listed under [Windows](docs/ARCHITECTURE.md#windows).

## Your servers, in one place

Add each machine once, then see them all side by side and act on any of them (made-up demo data):

<img src="docs/images/web-servers.png" width="640" alt="The Mopsy panel's overview: this computer and three servers with memory, pressure, leftovers and waiting requests">

```bash
mopsy remote add gpu-box me@10.0.0.8   # a Host from ~/.ssh/config works too
mopsy remote install gpu-box           # if mopsy isn't on it yet (asks first)
mopsy remote                           # every machine, one line each
mopsy panel                            # the same overview in your browser; servers can be added there too
```

The Mac's Settings → Servers, the Linux window and the Windows flyout show the same list. Mopsy uses your SSH config
and keys and never asks for a password. On the server it runs `mopsy serve --stdio` inside the SSH session: nothing
listens on a port and there is no token to copy. The web panel runs only on 127.0.0.1 with a token that is new on
each start, so other programs and web pages can't use it.

## With AI agents

The easiest way: copy this to your AI agent (Claude Code, Codex, Cursor, Windsurf, Gemini CLI, ZCode) and it
installs Mopsy if needed and connects it to itself:

> Install Mopsy (https://github.com/BradZhone/mopsy) if it isn't installed, asking me before you run the installer:
> on macOS or Linux `curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash`,
> on Windows in PowerShell `irm https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install.ps1 | iex`.
> Then run `mopsy mcp install --yes --only <which agent you are>` (if `mopsy` isn't found yet, it is
> `~/.local/bin/mopsy`, or `%LOCALAPPDATA%\Programs\Mopsy\mopsy.exe` on Windows), tell me to restart you, and
> check that Mopsy's status tool works.

Mopsy already installed? Settings → AI on a Mac has the same sentence with this copy's path, ready to copy, and
`mopsy mcp prompt` prints it anywhere. To do it yourself, `mopsy mcp install` sets up every agent it finds on this
computer: it uses the agent's own `mcp add` command where there is one and otherwise adds one entry to its settings
file, after backing the file up. `mopsy mcp config` prints the manual steps.

Then ask *"why is my computer slow?"* or tell it to call `can_start` before big builds. What agents may do without
asking is set in Settings → AI on a Mac, or with `mopsy config agent.autonomy 0|1|2`. Without MCP, agents can still
use the CLI; [llms.txt](llms.txt) tells them to stay read-only and ask you before cleaning anything.

**Mopsy coordinates your agents.** Each agent session (one Claude Code, Codex or ZCode window) is known by its own
process, so Mopsy can talk to it:

- **Before heavy work.** For Claude Code and Codex, `mopsy mcp install` also adds Mopsy's hooks (`--no-hooks` leaves
  them out; `mopsy hook remove` takes them out). When an agent is about to run a build, a test run, a bundler,
  containers or a local model while memory is nearly gone, Mopsy does what you chose in Settings → AI, or with
  `mopsy config steward.mode`. `remind` lets it run and tells the agent that memory is tight. `hold`, the default,
  holds the command back and tells the agent why. `free` first makes room, but only within what agents may do: it
  pauses low-priority tasks and unloads idle models. Ordinary commands pass in a few milliseconds.
- **When there is room again,** a held-back agent is told so with its next hook or Mopsy tool call. On Claude Code
  started with Mopsy as a channel (`--dangerously-load-development-channels server:mopsy`, while channels are in
  preview), the message arrives right away, even while the agent is idle.
- **Messages from you or the assistant.** Leave a session a message: in the assistant window's Agent coordination
  view, with `mopsy steward tell N "…"`, or by asking the assistant ("tell the Codex session to hold off its tests").
  `mopsy steward` lists the sessions and what the steward recently did.

<img src="docs/images/coordination.png" width="640" alt="The assistant window's Agent coordination view: the agent sessions running, with a Message button each, and the steward's recent decisions (made-up demo data)">

**The built-in assistant** uses your own model and works like a chat: it takes a look at the machine first, answers
as the reply streams in, and turns what it recommends into buttons (or `mopsy act` commands) that run only when you
press them, with the same confirmation as the panel. Conversations are kept, so a follow-up has the context. On a Mac
it has its own window: ask in the panel, or click the chat icon next to it (made-up demo data):

<img src="docs/images/assistant.png" width="640" alt="The assistant's window: an answer about why the Mac is slow, with Pause, End and Unload buttons for what it suggests">

Set it up in Settings → AI on a Mac; on Linux and Windows:

```bash
mopsy config assistant.format openai            # or anthropic
mopsy config assistant.base-url https://api.openai.com/v1
mopsy config assistant.model <model>
mopsy ask --set-key                             # the key, typed at a prompt or piped in; never in settings.json
mopsy config assistant.enabled on
mopsy ask                                       # a conversation: /do N runs a suggestion, /new starts over
mopsy ask "why is it slow?"                     # one question; -c continues the last conversation, --steps shows tool calls
```

Mopsy keeps the key itself, in an owner-only file encrypted for this computer (a copy can't be opened on another
one), and never asks for a password. Tokens per day are capped (`mopsy config assistant.daily-tokens 2m`, or
`unlimited`).

## Safety

| | |
| --- | --- |
| **Dry run first** | `mopsy sweep` only lists. Nothing is ended until you add `--yes` or click Clean in the panel. |
| **No pid mix-ups** | Every signal targets a `pid + start time` identity, re-checked right before sending. A recycled pid is never hit. |
| **Whole trees, caught** | Process trees are frozen, re-scanned, asked to exit, and only then force-ended. Children forked during the grace period are caught too. |
| **In use means hands off** | Open connections, CPU activity, recent log writes or a fresh start keep a process out of cleanup. |
| **Never touched** | tmux and screen sessions, services the system runs (launchd jobs, systemd services), apps you have open, your protect patterns, and root or other users' processes. |
| **Automation is opt-in** | Rules default to *ask*. *Auto* rules start in shadow mode, act only on the highest-confidence findings, and are rate-limited. |
| **One gate for everything** | Panels, CLI and AI agents all go through the same `ActionBroker`. Agents can't confirm on your behalf. |
| **Journal** | Every action is logged to an owner-only `journal.jsonl` (`~/Library/Logs/Mopsy` on a Mac). Leftovers can be restarted from history. |

How a process is judged, step by step, is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#how-a-leftover-is-judged).

## Command line

```bash
mopsy resources --json            # leftovers, running tasks, apps, containers, with actions and risk tiers
mopsy act <resource-id> end --yes # the same checks as the panel
mopsy plugins                     # installed plugins and the capabilities they declare
mopsy docker                      # containers: memory, CPU, idle state, x86 emulation
mopsy disk                        # developer caches Mopsy can clean
mopsy config [KEY [VALUE]]        # settings, e.g. mopsy config language ja
mopsy update                      # update to the latest release (Homebrew: brew upgrade --cask mopsy)
mopsy --help                      # everything else
```

The panels, the CLI and the MCP server share one settings file, so a change in one shows in the others.

**In 10 languages:** English, 简体中文, 繁體中文, 日本語, 한국어, Español, Français, Deutsch, Português and Русский. Mopsy and
its install script follow your system language. Change it in Settings → General on a Mac, with
`mopsy config language ja`, or per run with `mopsy --lang ja`.

## Roadmap

- **Windows**: Docker Desktop (it uses a named pipe) and cleaning disk caches into the Recycle Bin.
- **Signed and notarized Mac builds** once there is an Apple Developer account, then in-place updates.

Ideas and votes are welcome in [Discussions](https://github.com/BradZhone/mopsy/discussions). What changed in each
release, and what is waiting for the next one, is in [CHANGELOG.md](CHANGELOG.md).

## Contributing

Plugins are the easiest way in: a JSON pack or a small script in any language is enough, no rebuild needed.
[docs/PLUGINS.md](docs/PLUGINS.md) walks through all three kinds, and
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) shows how the pieces fit. Please read
[CONTRIBUTING.md](CONTRIBUTING.md) and the [Code of Conduct](CODE_OF_CONDUCT.md). Report security issues
privately as described in [SECURITY.md](SECURITY.md).

## Support

If Mopsy found something your computer was hiding, a ⭐ helps others find it. A screenshot of your
`mopsy sweep` result helps even more.

## License

[MIT](LICENSE). The name and logo identify official builds; see [TRADEMARK.md](TRADEMARK.md).
