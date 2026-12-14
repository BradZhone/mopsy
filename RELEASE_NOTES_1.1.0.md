# Mopsy 1.1.0

Mopsy now runs on Linux.

- **The `mopsy` command works on Linux** (x86_64 and aarch64). That includes the MCP server and the assistant. It's handy on GPU boxes, remote dev machines and CI hosts, where agents leave the most behind.
- **The same features as on the Mac:**
  - Leftover processes
  - Running tasks
  - AI agent sessions
  - Local models
  - Containers
  - Developer caches
  - Plugins
- **The same safety:** every process is identity-checked before it is ended, and every action is journaled.
- **One install command on both systems:**

```bash
curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
```
