# Mopsy 0.8.0

Mopsy now knows your AI tools, and everything it does runs through plugins behind one safety gate.

## Highlights

- **AI 工具 section.**
  - Lists running Claude Code, Codex, Gemini CLI, Cursor, Copilot, opencode, Amp and ZCode sessions, with the memory and MCP servers each one uses.
  - Shows models loaded in Ollama and LM Studio, which you can unload in one click.
  - Also lists running llama.cpp, MLX, vLLM and Jan servers.
- **Leftovers are traced to the agent that started them.** While that agent is still running, automation waits for an idle period first.
- **`mopsy sweep`.**
  - A dry run by default.
  - `--yes` cleans, then prints a one-line summary you can share.
  - Also new: `mopsy history` and `mopsy --version`.
- **Plugin architecture.**
  - Leftovers, running tasks, apps, AI tools, local models and containers are all plugins.
  - Every action goes through the `ActionBroker`, which applies risk tiers and confirmation rules the same way for the panel, the CLI and AI agents.
- **Settings → 插件.**
  - Turn plugins on or off and see what each one may do.
  - Choose what AI agents may do without asking.
- **Release installer.** `scripts/install-release.sh` verifies the SHA-256 of the download. It supports `--version`, `--prefix` and `--uninstall`.

## Checks

- `swift test`: 83 tests passed.
- `scripts/regression.sh`: every real-process check passed.
- Release app build, signature verification, and demo-mode UI snapshots.

## Install

See the README. Builds are ad-hoc signed and not notarized. If the first launch is blocked, open System Settings → Privacy & Security and choose **Open Anyway**.
