# ProcSweep v0.7.0

## Highlights

- New ProcSweep sweep-signal logo and reproducible icon generation.
- “谁在占内存” rows can gracefully exit or explicitly force-end current-user applications.
- Paging diagnostics and running-task controls help explain severe Mac stalls.
- Docker / OrbStack visibility, safe leftover cleanup, and conservative automation remain available.

## Checks performed

- `swift test`: 67 tests passed.
- `scripts/regression.sh`: all real-process checks passed with a dynamically allocated test port.
- Release app build, Info.plist validation, ad-hoc code-signature verification, and read-only UI snapshots passed.
- Research pages are labeled as historical design snapshots; current behavior is documented in the repository root.

## Licensing

ProcSweep is released under the MIT License. See [LICENSE](LICENSE), [CONTRIBUTING.md](CONTRIBUTING.md), and [SECURITY.md](SECURITY.md).
