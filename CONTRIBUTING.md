# Contributing to Mopsy

Thanks for helping improve Mopsy. It is a native utility for macOS, Linux and Windows that can inspect processes and send signals to processes owned by the current user, so changes must favor explicit behavior and safe failure over clever automation.

## Before opening a pull request

- Read the [README](README.md) ([中文](README.zh-CN.md)), especially the safety model and the distinction between leftovers, running tasks, containers, and memory-heavy applications.
- Do not include personal paths, process command lines, environment variables, tokens, screenshots containing private data, or machine-specific logs.
- Keep destructive behavior behind an explicit confirmation. Never add automatic handling for root or another user's processes without a separate, reviewed privilege design.
- Preserve PID + start-time identity checks for every signal path.
- Update user-facing documentation and `CHANGELOG.md` when behavior changes.

## Local development

Requirements:

- macOS 13 or later with the Swift Command Line Tools (Xcode is not required), or Linux with Swift 6.1
  (Windows builds run in CI, `windows.yml`, with the Swift toolchain for Windows)
- CI builds and tests every push on macOS (Apple Silicon), Linux (x86_64 and aarch64) and Windows x64

```bash
swift build
swift test
./scripts/regression.sh
./scripts/build-app.sh   # macOS: dist/Mopsy.app
```

The regression script starts throwaway processes under `/tmp/psv-reg`, verifies classification and cleanup, and removes them on exit. It must not be changed to target existing user processes.

To try commands that change settings without touching your own, point `MOPSY_HOME` at a scratch folder (changing `HOME` is not enough on macOS):

```bash
MOPSY_HOME=$(mktemp -d) .build/debug/mopsy config assistant.daily-tokens 2m
```

To render read-only UI screenshots:

```bash
dist/Mopsy.app/Contents/MacOS/MopsyApp --snapshot /tmp/mopsy-shots [dark]
```

Screenshots that get published (README, docs, issues, posts) must use made-up data, never your own machine:

```bash
MOPSY_FULL_LIST=1 MOPSY_LANG=en dist/Mopsy.app/Contents/MacOS/MopsyApp --snapshot /tmp/mopsy-shots --demo
# the terminal picture in the README
# the terminal animation in the README (MOPSY_LANG=zh for the Chinese one, mopsy-sweep-zh.gif)
(echo '$ mopsy sweep'; MOPSY_LANG=en mopsy sweep --demo; echo; echo '$ mopsy sweep --yes'; MOPSY_LANG=en mopsy sweep --demo --yes) \
  | swift scripts/make-terminal-shot.swift docs/images/mopsy-sweep.gif
# the 1280×640 social preview
swift scripts/make-icon.swift /tmp/mopsy-icon.png 1024 && swift scripts/make-social.swift /tmp/mopsy-icon.png docs/images/social-preview.png
```

### The Linux desktop panel (`desktop/`)

`mopsy-desktop`, the panel window the Linux tray opens, is a package of its own in `desktop/` so the main package
never depends on GTK. On Linux it needs the GTK 4 headers (`sudo apt install libgtk-4-dev`, or
`sudo dnf install gtk4-devel`). Use the clang that comes with the Swift toolchain: a distribution clang earlier on
`PATH` breaks debug builds (`unknown argument: '-index-store-path'`).

```bash
cd desktop
swift build --product mopsy-desktop
swift test                                   # PanelSections: what the window shows and asks
.build/debug/mopsy-desktop --demo            # an ordinary window with made-up data
.build/debug/mopsy-desktop --demo --popup    # the tray popup (closes on Esc or when it loses focus)
```

To try the whole click path, put the built `mopsy-desktop` next to `mopsy` (or on `PATH`) and run
`mopsy tray --demo`. On macOS the package also builds, with SwiftCrossUI's AppKit backend, for working on the
views; the window there doesn't close on focus loss. CI (`linux.yml`, job `desktop`) runs `ci/selftest.sh` and
`ci/tray-click.sh` under Xvfb and uploads screenshots. A release needs `desktop/Sources/mopsy-desktop/Version.swift`
bumped with `VERSION`; a test checks it.

## Code style

Match the surrounding Swift style: small focused types, comments where a platform behavior is non-obvious, and no unnecessary abstraction. Prefer the existing Swift Testing suite over XCTest. Keep the CLI and app on the same `MopsyCore` behavior instead of duplicating process logic.

## Architecture and plugins

New things to watch or clean belong in a plugin, not in the app or the kernel. Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [docs/PLUGINS.md](docs/PLUGINS.md) first. Every action must go through `ActionBroker`, declare its capability, and pick the lowest honest risk tier. Open an issue before starting on a large item.

## Pull requests

A useful pull request includes:

1. A short explanation of the user-visible behavior.
2. Tests for changed classification, identity, signal, or persistence behavior.
3. The exact commands run and their results.
4. The systems you tried it on (OS, version, architecture), and any permission requirements.

## Releases

Changes land on `main` and go under **Unreleased** in `CHANGELOG.md`; merging doesn't release anything.

- **Minor releases (1.x.0)** come about once a month, when Unreleased holds something worth updating for.
- **Patch releases (1.x.y)** only for a security issue, a crash, data loss or a regression that blocks people, and
  as soon as the fix is verified.
- Each release: CI green on all four workflows (macOS, Linux, Windows, Secrets), `VERSION` and
  `desktop/Sources/mopsy-desktop/Version.swift` bumped, `docs/releases/<version>.md` written, then the tag; the
  release workflow builds every platform's packages, and `scripts/update-tap.sh` updates Homebrew.

The app looks for a new release at most once a day, so fewer releases also mean fewer update prompts.
