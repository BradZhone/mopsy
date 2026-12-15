# Security Policy

## Scope

Mopsy is a local application for macOS, Linux and Windows. It reads process metadata, resource counters, local sockets, Docker-compatible local sockets, and user-owned settings. It can send signals to processes owned by the current user when the user explicitly asks it to do so.

Parts that are reachable from outside the process, and in scope:

- `mopsy panel`: an HTTP server bound to 127.0.0.1 only, with a per-start token and Host and Origin checks.
- `mopsy mcp` and `mopsy serve --stdio`: JSON over stdin/stdout; `serve` is what a remote machine runs inside your SSH session. Mopsy never opens a network port for remote access.
- The Linux tray's D-Bus objects on the session bus, and the Windows tray's window messages.
- The optional assistant, which sends redacted resource data to the model endpoint the user configured.

Mopsy does not request administrator privileges and intentionally does not operate on root or another user's processes.

## Reporting a vulnerability

Please do not open a public issue for a security-sensitive report. Use a private GitHub Security Advisory for the repository, or contact the repository maintainers privately through GitHub with:

- the affected version or commit;
- operating system, version and architecture;
- clear reproduction steps;
- expected and observed behavior;
- logs or screenshots with tokens and personal data removed.

Please allow time for investigation before public disclosure. Do not include live credentials, private process command lines, or unredacted environment variables in a report.

## Design expectations

- Every signal path must validate PID plus process start time.
- Forceful termination must be separate from graceful termination and require explicit confirmation.
- Settings and journals are user-owned files; environment variables are not persisted in the journal.
- New integrations must not silently publish host data or send process metadata to an external service.
