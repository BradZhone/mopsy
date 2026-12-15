#!/usr/bin/env bash
# CI: `mopsy tray --demo` with mopsy-desktop next to it, on a private session bus with a stand-in tray host. A left
# click (StatusNotifierItem.Activate, sent by gdbus with a position) must open the panel window by the icon, and the
# next click close it.
#   desktop/ci/tray-click.sh MOPSY MOPSY-DESKTOP OUT-DIR
# Needs DISPLAY, dbus-daemon, gdbus and ImageMagick's `import`.
set -euo pipefail
MOPSY="$1"; DESKTOP="$2"; OUT="$3"
mkdir -p "$OUT"
BIN=$(mktemp -d)
cp "$MOPSY" "$BIN/mopsy"; cp "$DESKTOP" "$BIN/mopsy-desktop"
export MOPSY_HOME; MOPSY_HOME=$(mktemp -d)
export MOPSY_LANG=en
LOCK="$MOPSY_HOME/desktop-panel.json"

dbus-daemon --session --fork --print-address=3 3>/tmp/click-bus.addr --print-pid=4 4>/tmp/click-bus.pid
export DBUS_SESSION_BUS_ADDRESS; DBUS_SESSION_BUS_ADDRESS=$(cat /tmp/click-bus.addr)
"$BIN/mopsy" tray --demo --no-open > "$OUT/tray.log" 2>&1 &
tray=$!
"$BIN/mopsy" tray --fake-watcher > "$OUT/watcher.log" 2>&1 &
watcher=$!
cleanup() { kill $tray $watcher "$(cat /tmp/click-bus.pid)" 2>/dev/null || true; }
trap cleanup EXIT
for _ in $(seq 1 40); do grep -q '^registered' "$OUT/watcher.log" && break; sleep 0.5; done
grep -q "Left-click the tray icon for the panel window ($BIN/mopsy-desktop)" "$OUT/tray.log"
name=org.kde.StatusNotifierItem-$tray-1
# With the desktop panel, the menu moves to the right button.
gdbus call --session --dest $name --object-path /StatusNotifierItem \
  --method org.freedesktop.DBus.Properties.Get org.kde.StatusNotifierItem ItemIsMenu | grep -q "false"

window_pid() { sed -n 's/.*"pid":\([0-9]*\).*/\1/p' "$LOCK" 2>/dev/null; }
activate() { gdbus call --session --dest $name --object-path /StatusNotifierItem --method org.kde.StatusNotifierItem.Activate -- "$1" "$2" > /dev/null; }

# First click, at the top right as on a GNOME or Ubuntu top bar: the window opens by it.
activate 1200 10
for _ in $(seq 1 100); do grep -q FIRST_FRAME "$OUT/tray.log" && break; sleep 0.1; done
grep -q FIRST_FRAME "$OUT/tray.log"
sleep 1.5
import -window root "$OUT/tray-click-open.png"
pid=$(window_pid)
echo "window pid $pid"
kill -0 "$pid"
grep -q "PLACE at=1200,10 .* moved=true" "$OUT/tray.log"
tr '\0' ' ' < /proc/$pid/cmdline | grep -q -- "--popup --at 1200,10 --demo"

# Second click: it closes (the tray signals the pid the lock names, after checking its start time).
activate 1200 10
for _ in $(seq 1 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
if kill -0 "$pid" 2>/dev/null; then echo "the second click didn't close the window"; exit 1; fi
sleep 0.6

# Third click opens it again, at a bottom-panel position this time (above the click).
activate 900 790
for _ in $(seq 1 100); do [ "$(window_pid)" != "$pid" ] && [ -n "$(window_pid)" ] && kill -0 "$(window_pid)" 2>/dev/null && break; sleep 0.1; done
again=$(window_pid)
[ "$again" != "$pid" ] && kill -0 "$again"
for _ in $(seq 1 50); do grep -q "PLACE at=900,790" "$OUT/tray.log" && break; sleep 0.1; done
grep "PLACE at=900,790" "$OUT/tray.log"
activate 900 790
for _ in $(seq 1 50); do kill -0 "$again" 2>/dev/null || break; sleep 0.1; done
! kill -0 "$again" 2>/dev/null
echo "--- tray log"; cat "$OUT/tray.log"
echo "tray click opens and closes the panel window"
