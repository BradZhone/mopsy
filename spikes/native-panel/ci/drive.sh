#!/usr/bin/env bash
# Runs the spike's self-test and, at each step it prints, takes a screenshot and samples the process.
#   ci/drive.sh BINARY OUT-DIR [LABEL]
# Linux: needs DISPLAY (Xvfb) and ImageMagick's `import`. Windows (Git Bash): uses ci/screenshot.ps1.
# APP_PATH: PATH for the app only (to prove it runs without the Swift toolchain on PATH). NO_SHOT=1: no screenshots.
set -uo pipefail
BIN="$1"; OUT="$2"; LABEL="${3:-run}"
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$OUT"
ACK="$(mktemp -d)"
LOG="$OUT/$LABEL.log"
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) OS=windows ;; *) OS=linux ;; esac

launched=$(date +%s%3N)
PATH="${APP_PATH:-$PATH}" MOPSY_LANG=en MOPSY_SPIKE_DIR="$ACK" "$BIN" > "$LOG" 2>&1 &
pid=$!
winpid=""
[ "$OS" = windows ] && { sleep 1; winpid=$(cat /proc/$pid/winpid 2>/dev/null || true); }

# "rss_kb private_kb cpu_ms"
sample() {
  if [ "$OS" = linux ]; then
    local rss pss cpu
    rss=$(awk '/^VmRSS/ {print $2}' /proc/$pid/status 2>/dev/null)
    pss=$(awk '/^Pss:/ {print $2}' /proc/$pid/smaps_rollup 2>/dev/null)
    cpu=$(awk -v t="$(getconf CLK_TCK)" '{print int(($14 + $15) * 1000 / t)}' /proc/$pid/stat 2>/dev/null)
    echo "${rss:-0} ${pss:-0} ${cpu:-0}"
  else
    powershell -NoProfile -Command "\$p = Get-Process -Id $winpid; '{0} {1} {2}' -f [int](\$p.WorkingSet64/1KB), [int](\$p.PrivateMemorySize64/1KB), [int]\$p.TotalProcessorTime.TotalMilliseconds"
  fi
}

shot() {
  [ -n "${NO_SHOT:-}" ] && return 0
  if [ "$OS" = linux ]; then import -window root "$OUT/$LABEL-$1.png"
  else powershell -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$HERE/screenshot.ps1")" "$(cygpath -w "$OUT/$LABEL-$1.png")"
  fi
}

wait_step() {
  for _ in $(seq 1 1800); do
    grep -q "STEP $1 " "$LOG" && return 0
    kill -0 $pid 2>/dev/null || { echo "app exited before step $1"; return 1; }
    sleep 0.1
  done
  echo "timed out waiting for step $1"; return 1
}

summary="$OUT/$LABEL-summary.txt"
: > "$summary"
note() { echo "$*" | tee -a "$summary"; }
fail=0
for step in shown confirming acted idle-shown hidden reopened; do
  wait_step "$step" || { fail=1; break; }
  case "$step" in
    shown)
      at=$(grep -o "STEP shown epoch_ms=[0-9]*" "$LOG" | grep -o "[0-9]*$")
      note "launch_to_shown_step_ms $((at - launched))  (includes the self-test's 0.5 s settle)"
      note "first_frame $(grep -o 'FIRST_FRAME.*' "$LOG" | head -1)"
      shot "$step"; note "sample_shown rss_kb/pss_or_private_kb/cpu_ms $(sample)" ;;
    idle-shown|hidden)
      # The app sits still for 15 s at these steps without polling anything; measure the middle 10 s.
      sleep 1; a=$(sample); sleep 10; b=$(sample)
      note "idle_$step start=[$a] end=[$b] cpu_ms_in_10s=$(( ${b##* } - ${a##* } ))"
      shot "$step" ;;
    *) shot "$step" ;;
  esac
  touch "$ACK/ack-$step"
done

for _ in $(seq 1 100); do kill -0 $pid 2>/dev/null || break; sleep 0.2; done
if kill -0 $pid 2>/dev/null; then echo "app still running after the self-test"; fail=1; fi
wait $pid; code=$?
note "exit_code $code"
grep -E "^\[spike\] (LINUX|PLACE|PLACE_CHECK|TRAY|ICON_RECT|SHOW|FOREGROUND|CLICK|OPEN|HIDE|IS_ACTIVE|FOCUS_LOSS|FD_SOURCE|ACTION|ATTACHED|MAIN)" "$LOG" | tee -a "$summary"
echo "--- full log"; cat "$LOG"
grep -q "FOCUS_LOSS hidden=true" "$LOG" || echo "WARNING: the panel did not hide when focus moved away"
[ $fail = 0 ] && [ $code = 0 ]
