# Mopsy 0.11.0

Mopsy now sees the dev services and virtual machines you forgot were running.

- **Dev services and VMs** is a new panel section. It lists:
  - running Homebrew services such as Postgres, MySQL and Redis, with how much memory each uses
  - booted iOS simulators
  - Android emulators
  - Gradle and Kotlin daemons
  - machines in Colima, Podman, Lima, minikube, k3d, UTM, Tart and Parallels

  Stop any of them with one click. Where the tool supports it, you can also suspend or pause.
- **Orphaned language servers** (rust-analyzer, gopls, tsserver, sourcekit-lsp…) that a crashed or closed editor left behind are now found as leftovers.
- **Release check:** each release build is now installed, run and uninstalled on a clean CI machine before it is published.
