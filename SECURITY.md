# Security Policy

## Scope

Mopsy is a local macOS application. It reads process metadata, resource counters, local sockets, Docker-compatible local sockets, and user-owned settings. It can send signals to processes owned by the current user when the user explicitly asks it to do so.

Mopsy does not request administrator privileges and intentionally does not operate on root or another user's processes.

## Reporting a vulnerability

Please do not open a public issue for a security-sensitive report. Use a private GitHub Security Advisory for the repository, or contact the repository maintainers privately through GitHub with:

- the affected version or commit;
- macOS version and architecture;
- clear reproduction steps;
- expected and observed behavior;
- logs or screenshots with tokens and personal data removed.

Please allow time for investigation before public disclosure. Do not include live credentials, private process command lines, or unredacted environment variables in a report.

## Design expectations

- Every signal path must validate PID plus process start time.
- Forceful termination must be separate from graceful termination and require explicit confirmation.
- Settings and journals are user-owned files; environment variables are not persisted in the journal.
- New integrations must not silently publish host data or send process metadata to an external service.
