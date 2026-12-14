# Mopsy 0.13.0

Mopsy now takes back disk space too, though only from developer caches that can be rebuilt.

- **Developer caches.** The panel, and `mopsy disk`, show how much space each cache takes:
  - npm, pnpm, Yarn, Bun, pip, uv, Homebrew, Go, SwiftPM and CocoaPods are cleaned with each tool's own command.
  - Xcode DerivedData, device support files, simulator caches and Gradle caches are moved to the Trash.
  - `node_modules`, `target`, `.build` and `.venv` folders in projects nobody has touched for a month are also moved to the Trash.
- **Safe defaults.** Nothing is cleaned automatically and nothing is deleted outright. For whole-disk cleanup we recommend [Mole](https://github.com/tw93/Mole).
