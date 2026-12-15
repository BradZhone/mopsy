#!/usr/bin/env bash
# CI: runs `mopsy-desktop --demo --popup --self-test`, takes a screenshot at each step it prints and samples the
# process, then checks the window closed itself when it lost the focus.
#   desktop/ci/selftest.sh BINARY OUT-DIR [LABEL]
# Needs DISPLAY (Xvfb with a window manager, for focus) and ImageMagick's `import`.
set -uo pipefail
BIN="$1"; OUT="$2"; LABEL="${3:-desktop}"
mkdir -p "$OUT"
ACK=$(mktemp -d)
export MOPSY_HOME; MOPSY_HOME=$(mktemp -d)
LOG="$OUT/$LABEL.log"
SUMMARY="$OUT/$LABEL-summary.txt"
: > "$SUMMARY"
note() { echo "$*" | tee -a "$SUMMARY"; }

launched=$(date +%s%3N)
MOPSY_LANG="${MOPSY_LANG:-en}" "$BIN" --demo --popup --at 1200,10 --self-test "$ACK" > "$LOG" 2>&1 &
pid=$!

# "rss_kb pss_kb cpu_ms"
sample() {
  local rss pss cpu
  rss=$(awk '/^VmRSS/ {print $2}' /proc/$pid/status 2>/dev/null)
  pss=$(awk '/^Pss:/ {print $2}' /proc/$pid/smaps_rollup 2>/dev/null)
  cpu=$(awk -v t="$(getconf CLK_TCK)" '{print int(($14 + $15) * 1000 / t)}' /proc/$pid/stat 2>/dev/null)
  echo "${rss:-0} ${pss:-0} ${cpu:-0}"
}
shot() { import -window root "$OUT/$LABEL-$1.png"; }
wait_step() {
  for _ in $(seq 1 1200); do
    grep -q "STEP $1 " "$LOG" && return 0
    kill -0 $pid 2>/dev/null || { echo "exited before step $1"; return 1; }
    sleep 0.1
  done
  echo "timed out waiting for step $1"; return 1
}

fail=0
for step in shown server confirming acted idle; do
  wait_step "$step" || { fail=1; break; }
  case "$step" in
    shown)
      at=$(grep -o "STEP shown epoch_ms=[0-9]*" "$LOG" | grep -o "[0-9]*$")
      note "launch_to_shown_ms $((at - launched)) (first collection and server summaries included)"
      note "$(grep -o 'FIRST_FRAME.*' "$LOG" | head -1)"
      note "$(grep -o 'PLACE.*' "$LOG" | tail -1)"
      shot "$step"; note "shown rss_kb/pss_kb/cpu_ms $(sample)" ;;
    idle)
      # The window sits still for 15 s here without polling; measure the middle 10 s.
      sleep 1; a=$(sample); sleep 10; b=$(sample)
      note "idle start=[$a] end=[$b] cpu_ms_in_10s=$(( ${b##* } - ${a##* } ))"
      shot "$step" ;;
    *) shot "$step" ;;
  esac
  touch "$ACK/ack-$step"
done

# Then the self-test takes the focus away, and the window must close itself.
for _ in $(seq 1 150); do kill -0 $pid 2>/dev/null || break; sleep 0.1; done
if kill -0 $pid 2>/dev/null; then echo "still running after losing the focus"; fail=1; kill $pid; fi
wait $pid; code=$?
note "exit_code $code"
grep -q "CLOSE focus lost" "$LOG" || { echo "didn't close on focus loss"; fail=1; }
grep -q '"closedAt"' "$MOPSY_HOME/desktop-panel.json" || { echo "the lock doesn't say it closed"; fail=1; }
echo "--- log"; cat "$LOG"
[ $fail = 0 ] && [ $code = 0 ]
