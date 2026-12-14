#!/bin/zsh
# Builds, then installs Mopsy.app into ~/Applications and links the CLI to ~/.local/bin/mopsy.
set -euo pipefail
cd "${0:A:h}/.."

./scripts/build-app.sh
DEST=${DEST:-$HOME/Applications}
mkdir -p "$DEST"

if pgrep -xq MopsyApp; then
  osascript -e 'tell application id "io.github.bradzhone.mopsy" to quit' 2>/dev/null || pkill -x MopsyApp || true
  for _ in {1..20}; do pgrep -xq MopsyApp || break; sleep 0.2; done
fi

rm -rf "$DEST/Mopsy.app"
cp -R dist/Mopsy.app "$DEST/Mopsy.app"

mkdir -p "$HOME/.local/bin"
LINK="$HOME/.local/bin/mopsy"
if [[ -e "$LINK" && ! -L "$LINK" ]]; then
  echo "skip: $LINK exists and is not a symlink"
else
  ln -sf "$DEST/Mopsy.app/Contents/Resources/mopsy" "$LINK"
fi
# Earlier builds were called ProcSweep: quit that copy and remove what it installed, so only one menu bar icon runs.
# Settings, history and the login item are migrated by the app on first launch.
if pgrep -xq ProcSweepApp; then
  osascript -e 'tell application id "io.github.bradzhone.procsweep" to quit' 2>/dev/null || pkill -x ProcSweepApp || true
  for _ in {1..20}; do pgrep -xq ProcSweepApp || break; sleep 0.2; done
fi
rm -rf "$DEST/ProcSweep.app"
for old in procsweep psw; do
  if [[ -L "$HOME/.local/bin/$old" && "$(readlink "$HOME/.local/bin/$old")" == *ProcSweep.app/* ]]; then rm -f "$HOME/.local/bin/$old"; fi
done

open "$DEST/Mopsy.app"
echo "installed $DEST/Mopsy.app; CLI: $LINK"
