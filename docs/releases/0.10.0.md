# Mopsy 0.10.0

Your AI agents can now talk to Mopsy.

- **`mopsy mcp`** is an MCP server for Claude Code, Codex, Cursor and other agents.
  - Before a big build, index or benchmark, an agent can ask whether there is enough memory (`can_start`).
  - It can register what it is running so you see the task by name.
  - It can ask for a cleanup, such as ending a leftover dev server or unloading an idle model.
- **You stay in charge.** An agent can only do what you allow in Settings → Plugins. Anything beyond that shows up in the menu bar as a request to approve or deny, and an agent can never confirm on your behalf.
- **Setup takes one command.** Run `mopsy mcp config`, or open Settings → Plugins → Connect AI agents.

```bash
claude mcp add --scope user mopsy -- ~/Applications/Mopsy.app/Contents/Resources/mopsy mcp
```
