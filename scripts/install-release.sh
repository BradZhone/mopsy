#!/bin/bash
# Installs a released Mopsy build without compiling:
#
#   curl -fsSL https://raw.githubusercontent.com/BradZhone/mopsy/main/scripts/install-release.sh | bash
#
# Options (after `bash -s --` when piped):
#   --version X.Y.Z   install that release instead of the latest
#   --prefix DIR      where the CLI links go (default ~/.local/bin; no sudo needed)
#   --apps DIR        where Mopsy.app goes (default ~/Applications)
#   --no-launch       don't quit a running copy or open the app afterwards (scripted installs, tests)
#   --uninstall       quit the app and remove the app, CLI links and login item; keeps settings and history
#
# Every download is checked against the SHA-256 published with the release.
set -euo pipefail

REPO="BradZhone/mopsy"
VERSION=""
PREFIX="$HOME/.local/bin"
APPS="$HOME/Applications"
UNINSTALL=0
LAUNCH=1

while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="${2#v}"; shift 2 ;;
    --prefix) PREFIX="$2"; shift 2 ;;
    --apps) APPS="$2"; shift 2 ;;
    --no-launch) LAUNCH=0; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    -h|--help) sed -n '2,14p' "$0" 2>/dev/null || true; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

say() { printf '%s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

OS=$(uname -s)
case "$OS" in
  Darwin|Linux) ;;
  *) die "Mopsy runs on macOS and Linux (Windows is planned)." ;;
esac

quit_app() {
  [ "$LAUNCH" = 1 ] || return 0
  if pgrep -xq MopsyApp; then
    osascript -e 'tell application id "io.github.bradzhone.mopsy" to quit' >/dev/null 2>&1 || pkill -x MopsyApp || true
    for _ in $(seq 1 20); do pgrep -xq MopsyApp || break; sleep 0.2; done
  fi
}

# Only removes links that point into a Mopsy app bundle, never a file the user put there.
remove_link() {
  if [ -L "$1" ] && readlink "$1" | grep -q "Mopsy.app/"; then rm -f "$1"; fi
}

# Linux: just the command-line tool (with its MCP server and assistant), installed to --prefix.
if [ "$OS" = Linux ]; then
  if [ "$UNINSTALL" = 1 ]; then
    rm -f "$PREFIX/mopsy"
    say "mopsy removed. Settings and history are kept in ~/.local/share/mopsy and ~/.local/state/mopsy."
    exit 0
  fi
  case "$(uname -m)" in
    x86_64|amd64) ARCH=x86_64 ;;
    aarch64|arm64) ARCH=aarch64 ;;
    *) die "no Linux build for $(uname -m) yet" ;;
  esac
  if [ -z "$VERSION" ]; then
    TAG=$(curl -fsSL --max-time 30 "https://api.github.com/repos/$REPO/releases/latest" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)
    VERSION="${TAG#v}"
    [ -n "$VERSION" ] || die "could not find the latest release of $REPO"
  fi
  TGZ="mopsy-$VERSION-linux-$ARCH.tar.gz"
  BASE="${MOPSY_DOWNLOAD_BASE:-https://github.com/$REPO/releases/download/v$VERSION}"
  TMP=$(mktemp -d "${TMPDIR:-/tmp}/mopsy-install.XXXXXX")
  trap 'rm -rf "$TMP"' EXIT
  say "Downloading mopsy ${VERSION} for Linux ${ARCH}..."
  curl -fsSL "$BASE/$TGZ" -o "$TMP/$TGZ" || die "download failed: $BASE/$TGZ"
  curl -fsSL "$BASE/$TGZ.sha256" -o "$TMP/$TGZ.sha256" || die "checksum download failed"
  EXPECTED=$(awk '{print $1}' "$TMP/$TGZ.sha256")
  ACTUAL=$(sha256sum "$TMP/$TGZ" | awk '{print $1}')
  [ -n "$EXPECTED" ] && [ "$EXPECTED" = "$ACTUAL" ] || die "checksum mismatch for $TGZ"
  tar -xzf "$TMP/$TGZ" -C "$TMP"
  mkdir -p "$PREFIX"
  install -m 0755 "$TMP/mopsy" "$PREFIX/mopsy"
  say "Installed mopsy $VERSION to $PREFIX/mopsy"
  case ":$PATH:" in *":$PREFIX:"*) ;; *) say "Add $PREFIX to your PATH to use mopsy." ;; esac
  say "Try: mopsy sweep    (a dry run; nothing is ended until you add --yes)"
  exit 0
fi

if [ "$UNINSTALL" = 1 ]; then
  quit_app
  remove_link "$PREFIX/mopsy"
  rm -rf "$APPS/Mopsy.app"
  # The login item is only removed if it launches the copy being uninstalled.
  AGENT="$HOME/Library/LaunchAgents/io.github.bradzhone.mopsy.plist"
  if [ -f "$AGENT" ] && grep -qF "$APPS/Mopsy.app" "$AGENT"; then
    launchctl bootout "gui/$(id -u)" "$AGENT" >/dev/null 2>&1 || true
    rm -f "$AGENT"
  fi
  say "Mopsy removed. Settings and history are kept in ~/Library/Application Support/Mopsy and ~/Library/Logs/Mopsy."
  exit 0
fi

if [ -z "$VERSION" ]; then
  # The latest release's tag, from the GitHub API (some networks block github.com but not the API).
  TAG=$(curl -fsSL --max-time 30 "https://api.github.com/repos/$REPO/releases/latest" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -1)
  VERSION="${TAG#v}"
  [ -n "$VERSION" ] && [ "$VERSION" != "latest" ] || die "could not find the latest release of $REPO"
fi

ZIP="Mopsy-$VERSION.zip"
BASE="${MOPSY_DOWNLOAD_BASE:-https://github.com/$REPO/releases/download/v$VERSION}"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/mopsy-install.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

say "Downloading Mopsy ${VERSION}..."
curl -fsSL "$BASE/$ZIP" -o "$TMP/$ZIP" || die "download failed: $BASE/$ZIP"
curl -fsSL "$BASE/$ZIP.sha256" -o "$TMP/$ZIP.sha256" || die "checksum download failed"
EXPECTED=$(awk '{print $1}' "$TMP/$ZIP.sha256")
ACTUAL=$(shasum -a 256 "$TMP/$ZIP" | awk '{print $1}')
[ -n "$EXPECTED" ] && [ "$EXPECTED" = "$ACTUAL" ] || die "checksum mismatch for $ZIP (expected $EXPECTED, got $ACTUAL)"

ditto -x -k "$TMP/$ZIP" "$TMP/unpacked"
[ -d "$TMP/unpacked/Mopsy.app" ] || die "the archive does not contain Mopsy.app"
# Downloaded with curl, so there is no quarantine flag; the app is ad-hoc signed, not notarized.
codesign --verify --strict "$TMP/unpacked/Mopsy.app" || die "the app's signature does not verify"

quit_app
mkdir -p "$APPS" "$PREFIX"
rm -rf "$APPS/Mopsy.app"
ditto "$TMP/unpacked/Mopsy.app" "$APPS/Mopsy.app"
for name in mopsy; do
  if [ -e "$PREFIX/$name" ] && [ ! -L "$PREFIX/$name" ]; then
    say "skip: $PREFIX/$name exists and is not a link"
  else
    ln -sf "$APPS/Mopsy.app/Contents/Resources/mopsy" "$PREFIX/$name"
  fi
done
[ "$LAUNCH" = 1 ] && open "$APPS/Mopsy.app"

say "Installed Mopsy $VERSION to $APPS/Mopsy.app"
case ":$PATH:" in *":$PREFIX:"*) ;; *) say "Add $PREFIX to your PATH to use mopsy." ;; esac
say "Try: mopsy sweep    (a dry run; nothing is ended until you add --yes)"
