#!/bin/zsh
# End-to-end check against real processes: starts throwaway orphans under /tmp/psv-reg, checks how the CLI
# classifies them, reaps them, and makes sure nothing is left. Touches only processes it started.
set -uo pipefail
cd "${0:A:h}/.."
swift build -c release --product mopsy >/dev/null || exit 1
PS="$(swift build -c release --show-bin-path)/mopsy"
D=/tmp/psv-reg
rm -rf "$D"; mkdir -p "$D/www"
PORT=$(python3 -I - <<'PY'
import socket
with socket.socket() as s:
    s.bind(("127.0.0.1", 0))
    print(s.getsockname()[1])
PY
)
[[ "$PORT" =~ '^[0-9]+$' ]] || { print "could not allocate a test port" >&2; exit 1; }
fail=0
ok()  { print -P "%F{green}✓%f $1" }
bad() { print -P "%F{red}✗%f $1"; fail=1 }

cleanup() {
  pkill -KILL -f "$D/" 2>/dev/null
  pkill -KILL -f "http.server $PORT" 2>/dev/null
  pkill -KILL -f "psv-reg-caffeinate" 2>/dev/null
}
trap cleanup EXIT

print 'setInterval(() => {}, 1e6)' > $D/dup.js
print 'process.stdin.resume(); setInterval(() => {}, 1e6)' > $D/fake-mcp.js
print 'import time; time.sleep(120)' > $D/child.py
print 'import socket, time; s = socket.create_connection(("127.0.0.1", int("'$PORT'"))); time.sleep(120)' > "$D/keeper.py"
cat > $D/storm.sh <<'EOF'
trap '' TERM
i=0
while [ $i -lt 150 ]; do python3 /tmp/psv-reg/child.py & i=$((i+1)); sleep 0.05; done
wait
EOF

( nohup python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$D/www" > "$D/static.log" 2>&1 < /dev/null & )
for i in 1 2 3; do ( nohup node $D/dup.js > $D/dup$i.log 2>&1 < /dev/null & ); done
( nohup node $D/fake-mcp.js --transport stdio > $D/mcp.log 2>&1 < /dev/null & )
sleep 2
touch -t $(date -v-2H +%Y%m%d%H%M) $D/*.log

json() { "$PS" --defaults --min-age 0 --json }
row() { python3 -c "
import json,sys; d=json.load(sys.stdin)
for f in d['findings']:
    if '$1' in f['command']: print(f['rule'], f['verdict'], f['pid'], '%.6f' % f['startTime'], '|'.join(f['blockers'])); break" }

out=$(json)
r=$(print -r -- "$out" | row "http.server $PORT")
[[ $r == orphan-static-server* ]] && ok "static server found: $r" || bad "static server: '$r'"
[[ $(print -r -- "$out" | python3 -c "import json,sys;print(any('局域网' in x for f in json.load(sys.stdin)['findings'] if '$PORT' in f['command'] for x in f['reasons']))") == True ]] \
  && ok "0.0.0.0 binding flagged" || bad "0.0.0.0 binding not flagged"
r=$(print -r -- "$out" | row "$D/dup.js"); [[ $r == *建议清理* || $r == *可自动清理* ]] && ok "3 duplicate orphans raised: $r" || bad "duplicates: '$r'"
r=$(print -r -- "$out" | row "fake-mcp.js"); [[ $r == orphan-mcp* ]] && ok "fake MCP found: $r" || bad "mcp: '$r'"

( nohup python3 $D/keeper.py > /dev/null 2>&1 < /dev/null & ); sleep 1.5
r=$(json | row "http.server $PORT"); [[ $r == *仅提示*外部连接* ]] && ok "client blocks cleanup: $r" || bad "client: '$r'"
pkill -f $D/keeper.py; sleep 0.5

set -- ${(z)$(json | row "http.server $PORT")}
pid=$3 st=$4
if [[ -z "$pid" || -z "$st" ]]; then
  bad "static server row missing; port=$PORT"
else
  "$PS" reap "$pid" 1 >/dev/null 2>&1 && bad "wrong start time was accepted" || ok "wrong start time refused"
  "$PS" reap "$pid" "$st" | grep -q '仍然存活：\[\]' && ok "static server reaped" || bad "static server reap"
fi

( nohup bash $D/storm.sh > $D/storm.log 2>&1 < /dev/null & ); sleep 1.2
root=$(pgrep -f "bash $D/storm.sh")
id=( ${(z)$("$PS" id $root)} )
res=$("$PS" reap ${id[1]} ${id[2]})
late=$(print -r -- "$res" | sed -nE 's/.*其中 ([0-9]+) 个.*/\1/p')
sleep 0.5
left=$(pgrep -f "$D/(storm.sh|child.py)" | wc -l | tr -d ' ')
[[ $left == 0 && $late -gt 0 ]] && ok "fork storm: $(print -r -- "$res" | head -1)，剩余 0" || bad "fork storm: late=$late left=$left"

for p in $(pgrep -f "$D/(dup|fake-mcp)"); do set -- ${(z)$("$PS" id $p)}; "$PS" reap $1 $2 >/dev/null; done
# Exit is asynchronous: give the last reaped processes up to 2 s to disappear from the process table.
for _ in {1..10}; do left=$(pgrep -f "$D/" | wc -l | tr -d ' '); [[ $left == 0 ]] && break; sleep 0.2; done
[[ $left == 0 ]] && ok "all test processes gone" || bad "$left test processes left"
exit $fail
