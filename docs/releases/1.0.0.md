# Mopsy 1.0

Everything planned for the Mac is in this release.

**Find out why your Mac is slow**
- Shows paging rate, memory pressure, the heavy tasks behind them, and memory per app.

**Sweep up what nobody uses**
- Finds leftover dev servers, MCP servers, test runners, headless browsers, agent background jobs and orphaned language servers.
- Checks each process's identity before signaling it, freezes the whole process tree first, and journals every cleanup.

**Know your AI tools**
- Shows Claude Code, Codex, Gemini CLI, Cursor, ZCode and other agent sessions, with their memory and MCP servers.
- Unload Ollama and LM Studio models with one click.

**Developer extras**
- Containers, VMs (Colima, Podman, Lima, minikube, k3d, UTM, Tart, Parallels) and dev services (Homebrew services, simulators, Gradle).
- Developer caches on disk.

**Talk to your agents**
- `mopsy mcp` gives agents a way to check headroom, register work and ask for cleanups.
- You approve any request from the menu bar.

**Optional assistant**
- Runs on your own OpenAI- or Anthropic-format model.
- Works within the same limits you set for agents.

**Extend it**
- Write plugins in Swift, as JSON packs, or as external executables in any language.

**Languages and updates**
- English and Chinese.
- A daily check for updates. To update, run `mopsy update` or `brew upgrade --cask mopsy`.

Next up: Linux, then Windows.
