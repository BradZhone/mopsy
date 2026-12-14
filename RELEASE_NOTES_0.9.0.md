# Mopsy 0.9.0

ProcSweep is now **Mopsy**, and it speaks English.

## Highlights

- **Meet Mopsy.** The app is now called Mopsy and has a new icon: a grid of processes with one lane swept clean by a glowing blade. The command is `mopsy`. Your settings, history and login item move over automatically the first time you launch it.
- **English and Chinese.** The menu bar panel, settings, notifications and CLI are available in both languages. By default Mopsy follows the macOS language. To switch, use Settings → General, or `mopsy --lang en|zh` for a single run.
- **AI tools.** You can see each Claude Code, Codex, Gemini CLI, Cursor or ZCode session with its memory use and MCP servers, and unload idle Ollama or LM Studio models in one click. Every leftover process is traced back to the agent that started it.
- **`mopsy sweep`.** It does a dry run first. Add `--yes` to clean, and it ends with a one-line summary you can share.
- **Safe by design.** Every action goes through a single gate that checks the process's identity and the action's risk tier, and asks you to confirm when needed. It never acts on system processes or other users' processes, and it keeps a journal you can restart processes from.

## Checks

- `swift test`: 84 tests passed.
- `scripts/regression.sh`: all real-process checks passed.
- Release build, signature verification, and English and Chinese demo snapshots.

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
```

Builds are ad-hoc signed and not notarized. If macOS blocks the first launch, open System Settings → Privacy & Security and click **Open Anyway**.
