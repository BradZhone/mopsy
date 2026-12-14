# Mopsy 0.15.0

Extend Mopsy without rebuilding it.

Put plugins in `~/Library/Application Support/Mopsy/plugins/`. There are two kinds:

- **JSON packs.** They recognize your own processes, such as workers, proxies or internal tools, by their command line, and can offer a Stop button.
- **External plugins.** Write them in any language as an executable that answers three JSON-RPC calls over stdio.

Either way, Mopsy stays in control. Only your own processes can be stopped, identities are checked before anything is ended, every action is journaled, and a plugin that hangs is timed out.

See [docs/PLUGINS.md](https://github.com/BradZhone/mopsy/blob/main/docs/PLUGINS.md).
