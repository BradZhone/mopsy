## What changes for the user

<!-- One or two sentences. -->

## Safety

- [ ] Every new action goes through `ActionBroker` with the right risk tier and capability
- [ ] Process signals use a `pid@start-time` identity checked right before signalling
- [ ] Nothing new acts on root or other users' processes, deletes files outright, or removes images/volumes
- [ ] No personal paths, command lines, tokens or logs in code, tests or screenshots

## Checks

- [ ] `swift test`
- [ ] `./scripts/regression.sh` (if process classification or signalling changed)
- [ ] `./scripts/build-app.sh` and a `--snapshot` render (if the UI changed)
- [ ] README / CHANGELOG / docs updated

macOS version and architecture tested:
