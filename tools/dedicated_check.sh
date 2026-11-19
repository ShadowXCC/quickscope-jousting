#!/usr/bin/env bash
# M24 dedicated server check (docs/DESIGN.md "Online play", the milestone row): two clients ride a
# match on a server nobody sits in, at 80 ms / 5% loss, with tickets, drop-outs, forfeits, a knight,
# a void, and the result POSTed to a stand-in for the service.
#
#   tools/dedicated_check.sh                    # every section, the server run from the project
#   DOCKER=1 tools/dedicated_check.sh           # the same, the server run from the image
#   SECTIONS="1 5" tools/dedicated_check.sh     # some of them
#   DELAY=0 LOSS=0 tools/dedicated_check.sh     # clean loopback, for comparison
#
# Sections:
#   1  a casual match ridden to its results: one results digest on both clients and in the signed
#      report; a forged, an unsigned, a wrong-match and an expired ticket all turned away with no
#      chair; a blip mid-match dialled back into the same chair; no succession order; CPU and RSS
#   2  a client SIGKILLed mid-match comes back to its chair on its (by then expired) ticket; its
#      rider was hittable while away; a player who never presses READY rides at the ready cap
#   3  ranked: a client killed and never back forfeits after 60 s - "Ann forfeits.", a loss
#   4  casual: a knight takes the chair after 60 s, and makes way when the player comes back
#   5  the server SIGKILLed mid-match: both clients give up dialling, "Server lost. Match void."
#   6  a no-show: void after the join window, the report naming who never came
#   7  the lifetime cap: void, reported, and the server gone
#   8  idle: a server waiting for players stays under an idle CPU cap
#   9  the same account signs in again elsewhere: the new connection takes the chair, and the old one
#      is sent home with "Signed in elsewhere." instead of dialling back
#   With DOCKER=1, also the image's size and its cold start.
#
# The stand-ins: tools/mint_ticket.py signs tickets as the service will, and tools/report_sink.py
# takes the report and checks its signature. Nothing here talks to Steam or Azure.
set -uo pipefail
cleanup() {
	pkill -P $$ >/dev/null 2>&1 || true
	if [[ "${DOCKER:-0}" == 1 ]]; then
		docker ps -q --filter "name=qsj-check-" | xargs -r docker kill >/dev/null 2>&1 || true
	fi
}
trap cleanup EXIT INT TERM

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="$ROOT/tools/godot.sh"
MINT="$ROOT/tools/mint_ticket.py"
SCENE="res://tests/net/dedicated_check.tscn"
PORT="${PORT:-47960}"
SINK_PORT="${SINK_PORT:-48991}"
DELAY="${DELAY:-40}"
JITTER="${JITTER:-8}"
LOSS="${LOSS:-5}"
SEED="${SEED:-20261119}"
DOCKER="${DOCKER:-0}"
IMAGE="${IMAGE:-qsj-server:latest}"
SECTIONS="${SECTIONS:-1 2 3 4 5 6 7 8 9}"
# Idle CPU, percent of one core, that a server waiting for players may use.
IDLE_CPU_CAP="${IDLE_CPU_CAP:-10}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"
BUILD="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/project.godot")"

ANN=76561190000000001
BO=76561190000000002
link=("--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS" "--seed=$SEED")
rtt=$(python3 -c "print(2 * $DELAY)")
echo "== dedicated check: ${rtt} ms rtt, ${JITTER} ms jitter, ${LOSS}% loss; build $BUILD"
echo "   server: $([[ $DOCKER == 1 ]] && echo "the image $IMAGE" || echo "the project, --dedicated"); logs in $OUT"

fails=0
bad() { echo "FAIL $1"; fails=$((fails+1)); }
good() { echo "ok   $1"; }
expect() { if eval "$1"; then good "$2"; else bad "$2"; fi; }

# The docker bridge's gateway: where a container finds this machine (the sink listens there).
SINK_HOST=127.0.0.1
if [[ $DOCKER == 1 ]]; then
	SINK_HOST="$(docker network inspect bridge -f '{{(index .IPAM.Config 0).Gateway}}')"
	docker image inspect "$IMAGE" >/dev/null 2>&1 || { echo "no image $IMAGE: run tools/server_image.sh"; exit 2; }
fi

# --- Pieces ---

# orders <dir> <match> <mode> <extra json fields...>: writes <dir>/orders.json (keys included) and
# <dir>/orders.env.json (without them, for a container's environment).
orders() {
	local dir="$1" match="$2" mode="$3"; shift 3
	python3 - "$dir" "$match" "$mode" "$TICKET_KEY" "$REPORT_KEY" "$SINK_HOST" "$SINK_PORT" "$DOCKER" "$PORT" "$@" <<'PY'
import json, sys
d, match, mode, tk, rk, host, sport, docker, port, *extra = sys.argv[1:]
o = {"match": match, "mode": mode, "team": 1,
     "seats": [{"account": "76561190000000001", "target": 0}, {"account": "76561190000000002", "target": 2}],
     "report_url": f"http://{host}:{sport}/matches/{match}/result",
     "port": 47910 if docker == "1" else int(port), "linger_sec": 10, "wins": 1, "world_seed": 24}
for e in extra:
    k, v = e.split("=", 1)
    o[k] = json.loads(v)
json.dump(o, open(f"{d}/orders.env.json", "w"))
o.update({"ticket_key": tk, "report_key": rk})
json.dump(o, open(f"{d}/orders.json", "w"))
PY
}

# server <dir>: starts the server, sets SRV (a PID, or a container name).
server() {
	local dir="$1"
	if [[ $DOCKER == 1 ]]; then
		SRV="qsj-check-$(basename "$dir")-$$"
		docker run --rm --name "$SRV" -p "$PORT:47910/udp" \
			-e QSJ_ORDERS="$(cat "$dir/orders.env.json")" -e QSJ_TICKET_KEY="$TICKET_KEY" \
			-e QSJ_REPORT_KEY="$REPORT_KEY" "$IMAGE" "${link[@]}" >"$dir/server.log" 2>&1 &
		SRV_PID=$!
	else
		"$GODOT" --headless -- --dedicated --orders="$dir/orders.json" "${link[@]}" \
			>"$dir/server.log" 2>&1 &
		SRV_PID=$!
		SRV=$SRV_PID
	fi
	for _ in $(seq 1 240); do
		grep -q "^\[room\] open on a dedicated server" "$dir/server.log" 2>/dev/null && return 0
		kill -0 $SRV_PID 2>/dev/null || break
		sleep 0.25
	done
	echo "   the server did not come up:"; tail -5 "$dir/server.log" | sed 's/^/     /'
	return 1
}

kill_server() {
	if [[ $DOCKER == 1 ]]; then docker kill -s KILL "$SRV" >/dev/null 2>&1; else kill -KILL "$SRV_PID" 2>/dev/null; fi
	wait "$SRV_PID" 2>/dev/null
}

# The process ID of the server's game itself, for /proc.
server_pid() {
	if [[ $DOCKER == 1 ]]; then docker inspect -f '{{.State.Pid}}' "$SRV" 2>/dev/null
	else echo "$SRV_PID"; fi  # tools/godot.sh execs Godot, so the PID is the game's
}

# ticket <account> <name> [extra mint args]
ticket() { "$MINT" ticket "--key=$TICKET_KEY" --match "$MATCH" --account "$1" --name "$2" "${@:3}"; }

# client <dir> <name> <ticket> [driver args...]: sets CPID.
client() {
	local dir="$1" name="$2" tk="$3"; shift 3
	"$GODOT" --headless "$SCENE" -- "--name=$name" "--ticket=$tk" "--port=$PORT" "${link[@]}" \
		"--stats-path=$dir/${name}_stats.json" "--settings-path=$dir/${name}_settings.json" \
		"--no-discord" "--no-steam" "--mute" "$@" >"$dir/$name.log" 2>&1 &
	CPID=$!
}

# SIGKILL a client and reap it quietly (bash would announce "Killed" with the whole command line).
kill_client() { kill -KILL "$1" 2>/dev/null; wait "$1" 2>/dev/null; }

passed() { grep -q "^DEDI ${1^^} PASS" "$2/$1.log"; }

# Wait for a line in a log, up to <sec>.
wait_for() {
	local pattern="$1" file="$2" sec="$3"
	for _ in $(seq 1 $((sec * 4))); do
		grep -q -- "$pattern" "$file" 2>/dev/null && return 0
		sleep 0.25
	done
	return 1
}

wait_server_gone() {
	local sec="$1"
	for _ in $(seq 1 $((sec * 4))); do
		kill -0 "$SRV_PID" 2>/dev/null || return 0
		sleep 0.25
	done
	return 1
}

# The report for this section's match, as the sink wrote it: "status verified body-json".
report_field() {
	python3 - "$OUT/reports.jsonl" "$MATCH" "$1" <<'PY'
import json, sys
path, match, expr = sys.argv[1:]
rows = []
try:
    for line in open(path):
        r = json.loads(line)
        if r.get("match") == match:
            rows.append(r)
except FileNotFoundError:
    pass
r = rows[-1] if rows else {}
b = r.get("body") or {}
p = {x["account"]: x for x in b.get("players", [])}
try:
    print(eval(expr, {"r": r, "b": b, "p": p, "rows": rows}))
except (KeyError, TypeError, IndexError):
    print(None)  # no such report, or not that shape: the expectation fails on its own line
PY
}

common_logs() {
	local dir="$1"
	expect "! grep -l 'SCRIPT ERROR' $dir/*.log >/dev/null 2>&1" "no script errors in any log"
	expect "! grep -l '^\[migrate\] succession' $dir/*.log >/dev/null 2>&1" "no succession order in any log"
	expect "! grep -q -- '-> peer 1\$' $dir/server.log" "the server never takes a chair"
}

# CPU (percent of one core) and peak RSS (MB) of PID over the run, sampled each second until the
# file STOP exists. Writes "<cpu_avg> <rss_peak_mb>" to <out>.
sample() {
	local pid="$1" out="$2" stop="$3"
	(
		local hz; hz=$(getconf CLK_TCK)
		local t0 c0 peak=0 t1 c1 rss
		t0=$(date +%s.%N); c0=$(awk '{print $14+$15}' "/proc/$pid/stat" 2>/dev/null || echo 0)
		t1=$t0; c1=$c0
		while [[ ! -e "$stop" ]] && [[ -e "/proc/$pid" ]]; do
			rss=$(awk '/VmRSS/ {print $2}' "/proc/$pid/status" 2>/dev/null || echo 0)
			(( rss > peak )) && peak=$rss
			t1=$(date +%s.%N); c1=$(awk '{print $14+$15}' "/proc/$pid/stat" 2>/dev/null || echo "$c0")
			sleep 1
		done
		python3 -c "print('%.1f %.0f' % (100.0 * ($c1 - $c0) / $hz / max(0.001, $t1 - $t0), $peak / 1024.0))" >"$out"
	) &
}

TICKET_KEY="$("$MINT" key)"
REPORT_KEY="$("$MINT" key)"
python3 "$ROOT/tools/report_sink.py" "--key=$REPORT_KEY" --out "$OUT/reports.jsonl" --bind "$SINK_HOST" \
	--port "$SINK_PORT" >"$OUT/sink.log" 2>&1 &
# Every key is passed as --key=...: a base64url key can start with "-", which argparse would take
# for an option (it did, one run in 64, and the sink never came up).
wait_for "^report sink on" "$OUT/sink.log" 10 || { echo "the report sink did not start:"; cat "$OUT/sink.log"; exit 2; }

want() { [[ " $SECTIONS " == *" $1 "* ]]; }

# --- 1: a match to its results ---
if want 1; then
	echo; echo "== 1. a casual match to its results, with forgers and a blip"
	D="$OUT/s1"; mkdir -p "$D"; MATCH="m-check1-$$"
	orders "$D" "$MATCH" casual 'wins=2'
	if server "$D"; then
		sample "$(server_pid)" "$D/cpu" "$D/stop"
		client "$D" Ann "$(ticket $ANN Ann)" --expect=complete --target=0 --blip-at=8; ann=$CPID
		client "$D" Bo "$(ticket $BO Bo)" --expect=complete --target=2; bo=$CPID
		wait_for "^\[dedicated\] everyone is in" "$D/server.log" 60
		# Turned away: signed with the wrong key, unsigned, for another match, and expired unused.
		client "$D" Mal "$("$MINT" ticket "--key=$("$MINT" key)" --match "$MATCH" --account $ANN --name Mal)" \
			--expect=refused "--line=Ticket refused."; mal=$CPID
		client "$D" Nan "$("$MINT" ticket "--key=$TICKET_KEY" --match "$MATCH" --account $ANN --alg none)" \
			--expect=refused "--line=Ticket refused."; nan=$CPID
		client "$D" Eve "$("$MINT" ticket "--key=$TICKET_KEY" --match "m-elsewhere" --account $ANN --name Eve)" \
			--expect=refused "--line=Wrong server."; eve=$CPID
		client "$D" Old "$(ticket $BO Old --issued=-400)" --expect=refused "--line=Ticket expired."; old=$CPID
		wait $ann $bo $mal $nan $eve $old
		wait_server_gone 60; srv_rc=$?
		touch "$D/stop"; sleep 1.2
		for who in Ann Bo Mal Nan Eve Old; do expect "passed $who $D" "$who passes, in their own words"; done
		grep -hE "^DEDI (FAIL) " "$D"/*.log | sed 's/^/     /'
		a=$(sed -n 's/^DEDI Ann results=//p' "$D/Ann.log"); b=$(sed -n 's/^DEDI Bo results=//p' "$D/Bo.log")
		r=$(report_field "b.get('digest')")
		expect '[[ -n "$a" && "$a" == "$b" && "$a" == "$r" ]]' "one results digest on Ann, Bo and the report ($a / $b / $r)"
		v=$(report_field "r.get('verified')"); why=$(report_field "b.get('reason')")
		expect '[[ $v == True ]]' "the report's signature checks out"
		expect '[[ $why == complete ]]' "the report says complete ($why)"
		w=$(report_field "b.get('winner')"); outs=$(report_field "'/'.join(sorted(x['outcome'] for x in p.values()))")
		expect '[[ $outs == loss/win ]]' "one win and one loss in the report ($outs; lane $w won)"
		n=$(grep -c "ticket refused" "$D/server.log")
		expect '[[ $n -eq 4 ]]' "four tickets refused at the server ($n)"
		expect "grep -q 'Ann drops the link' $D/Ann.log && grep -q 'back on the server' $D/Ann.log" "Ann's blip: dropped and dialled back"
		expect '[[ $srv_rc -eq 0 ]]' "the server shut itself down after the match"
		common_logs "$D"
		read -r cpu rss <"$D/cpu"; echo "   server during the match: ${cpu}% of a core, ${rss} MB peak RSS"
	else bad "the server came up"; fi
fi

# --- 2: killed and back ---
if want 2; then
	echo; echo "== 2. a client killed mid-match comes back on its ticket; the ready cap"
	D="$OUT/s2"; mkdir -p "$D"; MATCH="m-check2-$$"
	# First to 5: Bo keeps shooting while Ann is away (that is the point), and must not win it all
	# before she is back.
	orders "$D" "$MATCH" casual 'wins=5' 'ready_sec=12'
	if server "$D"; then
		# A ticket that has expired by the time it is shown again: the return rule, not the clock.
		ann_ticket="$(ticket $ANN Ann --ttl=20)"
		client "$D" Ann "$ann_ticket" --expect=away --target=0; ann=$CPID
		client "$D" Bo "$(ticket $BO Bo)" --expect=complete --target=2 --ready-after=-1 --timeout=400; bo=$CPID
		wait_for "^DEDI Ann rides" "$D/Ann.log" 120
		sleep 6
		kill_client $ann; echo "   Ann killed"
		wait_for "^\[dedicated\] $ANN dropped" "$D/server.log" 30
		sleep 10
		client "$D" Ann2 "$ann_ticket" --expect=complete --target=0 --timeout=400; ann2=$CPID
		wait $ann2 $bo
		wait_server_gone 60
		expect "passed Ann2 $D && passed Bo $D" "Ann (back) and Bo pass"
		grep -hE "^DEDI (FAIL) " "$D"/*.log | sed 's/^/     /'
		expect "grep -q '^\[dedicated\] the ready cap' $D/server.log" "Bo never pressed READY and rode at the cap"
		expect "grep -q '$ANN is back on a returning ticket' $D/server.log" "Ann came back on her expired ticket"
		h=$(grep -c "the absent rider in lane A primary is hit" "$D/server.log")
		expect '[[ $h -ge 1 ]]' "Ann's rider was hit while she was away ($h)"
		a=$(sed -n 's/^DEDI Ann2 results=//p' "$D/Ann2.log"); b=$(sed -n 's/^DEDI Bo results=//p' "$D/Bo.log")
		r=$(report_field "b.get('digest')")
		expect '[[ -n "$a" && "$a" == "$b" && "$a" == "$r" ]]' "one results digest after the return ($a / $b / $r)"
		common_logs "$D"
	else bad "the server came up"; fi
fi

# --- 3: ranked forfeit ---
if want 3; then
	echo; echo "== 3. ranked: gone longer than 60 s is a forfeit"
	D="$OUT/s3"; mkdir -p "$D"; MATCH="m-check3-$$"
	orders "$D" "$MATCH" ranked 'wins=5'
	if server "$D"; then
		client "$D" Ann "$(ticket $ANN Ann)" --expect=away --target=0; ann=$CPID
		# Bo holds fire: a rider left neutral is a sitting duck, and a champion would win the match
		# long before the 60 s are up - a loss for Ann either way, but not the forfeit this measures.
		client "$D" Bo "$(ticket $BO Bo)" --expect=complete --target=2 "--note=Ann forfeits." --timeout=400 \
			--hold-fire; bo=$CPID
		wait_for "^DEDI Ann rides" "$D/Ann.log" 120
		sleep 5
		kill_client $ann; echo "   Ann killed, and stays away"
		wait $bo
		wait_server_gone 60
		expect "passed Bo $D" "Bo passes: \"Ann forfeits.\" on the results"
		grep -hE "^DEDI (FAIL) " "$D"/*.log | sed 's/^/     /'
		why=$(report_field "b.get('reason')"); ao=$(report_field "p['$ANN']['outcome']"); bo_o=$(report_field "p['$BO']['outcome']")
		expect '[[ $why == forfeit ]]' "the report says forfeit ($why)"
		expect '[[ $ao == left && $bo_o == win ]]' "Ann left (a loss), Bo won ($ao, $bo_o)"
		common_logs "$D"
	else bad "the server came up"; fi
fi

# --- 4: casual knight ---
if want 4; then
	echo; echo "== 4. casual: a knight takes the chair after 60 s, and makes way"
	D="$OUT/s4"; mkdir -p "$D"; MATCH="m-check4-$$"
	orders "$D" "$MATCH" casual 'wins=5'
	if server "$D"; then
		ann_ticket="$(ticket $ANN Ann)"
		client "$D" Ann "$ann_ticket" --expect=away --target=0; ann=$CPID
		# Bo holds fire until Ann has been back three seconds, so the knight cannot be outscored first.
		client "$D" Bo "$(ticket $BO Bo)" --expect=complete --target=2 --timeout=500 --fire-after=3; bo=$CPID
		wait_for "^DEDI Ann rides" "$D/Ann.log" 120
		sleep 5
		kill_client $ann; echo "   Ann killed"
		if wait_for "rides for $ANN" "$D/server.log" 90; then
			good "a knight rides for Ann after 60 s: $(sed -n "s/^\[dedicated\] \(k[0-9]*\) rides for.*/\1/p" "$D/server.log")"
			sleep 6
			client "$D" Ann2 "$ann_ticket" --expect=complete --target=0 --timeout=400; ann2=$CPID
			wait $ann2
		else bad "a knight rides for Ann"; fi
		wait $bo
		wait_server_gone 60
		expect "passed Ann2 $D && passed Bo $D" "Ann (back) and Bo pass"
		grep -hE "^DEDI (FAIL) " "$D"/*.log | sed 's/^/     /'
		expect "grep -q 'the knight makes way' $D/server.log" "the knight made way for Ann"
		expect "grep -q '^\[chat\] A knight rides for Ann' $D/Bo.log" "Bo was told: \"A knight rides for Ann.\""
		kn=$(report_field "p['$ANN'].get('knight', '')"); ao=$(report_field "p['$ANN']['outcome']")
		expect '[[ $kn == k* && $ao != left ]]' "the report notes the knight ($kn), and Ann did not leave ($ao)"
		common_logs "$D"
	else bad "the server came up"; fi
fi

# --- 5: the server dies ---
if want 5; then
	echo; echo "== 5. the server killed mid-match: void"
	D="$OUT/s5"; mkdir -p "$D"; MATCH="m-check5-$$"
	orders "$D" "$MATCH" ranked 'wins=5'
	if server "$D"; then
		client "$D" Ann "$(ticket $ANN Ann)" --expect=lost --reconnect-window=12; ann=$CPID
		client "$D" Bo "$(ticket $BO Bo)" --expect=lost --reconnect-window=12; bo=$CPID
		wait_for "^\[room\] riding" "$D/server.log" 120
		sleep 6
		kill_server; echo "   the server killed"
		wait $ann $bo
		expect "passed Ann $D && passed Bo $D" "both sent home: \"Server lost. Match void.\""
		grep -hE "^DEDI (FAIL) " "$D"/*.log | sed 's/^/     /'
		nr=$(report_field "len(rows)")
		expect '[[ $nr -eq 0 ]]' "no report: the service voids a server that never reported (M25)"
		expect "! grep -l 'SCRIPT ERROR' $D/Ann.log $D/Bo.log >/dev/null" "no script errors"
	else bad "the server came up"; fi
fi

# --- 6: a no-show ---
if want 6; then
	echo; echo "== 6. a no-show: void after the join window"
	D="$OUT/s6"; mkdir -p "$D"; MATCH="m-check6-$$"
	orders "$D" "$MATCH" ranked 'join_sec=12'
	if server "$D"; then
		client "$D" Ann "$(ticket $ANN Ann)" --expect=notice "--line=A rider didn't arrive. Match void."; ann=$CPID
		wait $ann
		wait_server_gone 60; srv_rc=$?
		expect "passed Ann $D" "Ann sent home: \"A rider didn't arrive. Match void.\""
		why=$(report_field "b.get('reason') + '/' + b.get('cause')"); ao=$(report_field "p['$ANN']['outcome']"); bo_o=$(report_field "p['$BO']['outcome']")
		expect '[[ $why == void/no_show ]]' "the report: void, no-show ($why)"
		expect '[[ $bo_o == no_show && $ao == void ]]' "Bo is named the no-show; Ann's match is void ($bo_o, $ao)"
		expect '[[ $srv_rc -eq 0 ]]' "the server shut itself down"
		common_logs "$D"
	else bad "the server came up"; fi
fi

# --- 7: the lifetime cap ---
if want 7; then
	echo; echo "== 7. the lifetime cap"
	D="$OUT/s7"; mkdir -p "$D"; MATCH="m-check7-$$"
	orders "$D" "$MATCH" casual 'lifetime_sec=25' 'ready_sec=600'
	if server "$D"; then
		started=$(date +%s)
		client "$D" Ann "$(ticket $ANN Ann)" --expect=notice "--line=Server time limit. Match void." --ready-after=-1; ann=$CPID
		client "$D" Bo "$(ticket $BO Bo)" --expect=notice "--line=Server time limit. Match void." --ready-after=-1; bo=$CPID
		wait $ann $bo
		wait_server_gone 80; srv_rc=$?
		took=$(( $(date +%s) - started ))
		expect "passed Ann $D && passed Bo $D" "both sent home: \"Server time limit. Match void.\""
		why=$(report_field "b.get('cause')"); v=$(report_field "r.get('verified')")
		expect '[[ $why == lifetime && $v == True ]]' "the report: void at the lifetime cap, signed ($why, $v)"
		expect '[[ $srv_rc -eq 0 ]]' "the server gone ${took} s after starting (cap 25 s)"
		common_logs "$D"
	else bad "the server came up"; fi
fi

# --- 8: idle ---
if want 8; then
	echo; echo "== 8. idle: a server waiting for players"
	D="$OUT/s8"; mkdir -p "$D"; MATCH="m-check8-$$"
	orders "$D" "$MATCH" casual 'join_sec=40'
	if server "$D"; then
		sleep 3
		sample "$(server_pid)" "$D/cpu" "$D/stop"
		sleep 20
		touch "$D/stop"; sleep 1.5
		read -r cpu rss <"$D/cpu"
		expect "python3 -c 'import sys; sys.exit(0 if $cpu < $IDLE_CPU_CAP else 1)'" "idle at ${cpu}% of a core (cap ${IDLE_CPU_CAP}%), ${rss} MB RSS"
		kill_server
	else bad "the server came up"; fi
fi

# --- 9: signed in twice ---
if want 9; then
	echo; echo "== 9. the same account signs in again elsewhere"
	D="$OUT/s9"; mkdir -p "$D"; MATCH="m-check9-$$"
	orders "$D" "$MATCH" casual 'wins=3'
	if server "$D"; then
		client "$D" Ann "$(ticket $ANN Ann)" --expect=complete --target=0 --timeout=400 --fire-after=3; ann=$CPID
		client "$D" Bo "$(ticket $BO Bo)" --expect=replaced "--line=Signed in elsewhere." --target=2 --hold-fire; bo=$CPID
		wait_for "^DEDI Bo rides" "$D/Bo.log" 120
		sleep 3
		# Bo again, on a fresh ticket of his own, while the first connection is still riding.
		client "$D" Bo2 "$(ticket $BO Bo)" --expect=complete --target=2 --timeout=400; bo2=$CPID
		wait $ann $bo $bo2
		wait_server_gone 60
		expect "passed Ann $D && passed Bo $D && passed Bo2 $D" "Ann and the second Bo ride it out; the first Bo is sent home"
		grep -hE "^DEDI (FAIL) " "$D"/*.log | sed 's/^/     /'
		expect "grep -q 'is replaced by peer' $D/server.log" "the server hands the chair to the new connection"
		expect "! grep -q 'back on the server' $D/Bo.log" "the first Bo does not dial back in"
		a=$(sed -n 's/^DEDI Ann results=//p' "$D/Ann.log"); b=$(sed -n 's/^DEDI Bo2 results=//p' "$D/Bo2.log")
		r=$(report_field "b.get('digest')")
		expect '[[ -n "$a" && "$a" == "$b" && "$a" == "$r" ]]' "one results digest ($a / $b / $r)"
		common_logs "$D"
	else bad "the server came up"; fi
fi

# --- The image ---
if [[ $DOCKER == 1 ]]; then
	echo; echo "== the image"
	bytes=$(docker image inspect -f '{{.Size}}' "$IMAGE")
	gz=$(docker save "$IMAGE" | gzip -1 | wc -c)
	echo "   $IMAGE: $((bytes / 1048576)) MB unpacked, $((gz / 1048576)) MB to pull (gzip -1, about what a registry ships)"
	# Warm: the image already here, as on a second match on a warm host.
	D="$OUT/cold"; mkdir -p "$D"; MATCH="m-cold-$$"
	orders "$D" "$MATCH" casual 'join_sec=5'
	t0=$(date +%s.%N); server "$D"; t1=$(date +%s.%N); kill_server
	echo "   warm start (docker run to listening): $(python3 -c "print('%.2f s' % ($t1 - $t0))")"
	# Cold: the game's layers unpacked from nothing, which is the part of a pull that is not the
	# network. Every tag of the image goes, or Docker keeps its layers and the load is free; the
	# distroless base stays (its layers would come back too, but a later build would then pull it).
	tags=$(docker image inspect -f '{{join .RepoTags " "}}' "$IMAGE")
	# shellcheck disable=SC2086
	docker save $tags -o "$D/image.tar"
	# shellcheck disable=SC2086
	docker rmi $tags >/dev/null
	t0=$(date +%s.%N); docker load -i "$D/image.tar" >/dev/null; t1=$(date +%s.%N)
	server "$D"; t2=$(date +%s.%N); kill_server
	rm -f "$D/image.tar"
	echo "   cold start: the game's layers loaded in $(python3 -c "print('%.2f s' % ($t1 - $t0))"), then run to listening $(python3 -c "print('%.2f s' % ($t2 - $t1))")"
	echo "   (on Azure the pull's network time comes first: about $((gz / 1048576)) MB from the registry)"
fi

echo
if (( fails == 0 )); then
	echo "== DEDICATED CHECK PASS"
	exit 0
fi
echo "== DEDICATED CHECK FAIL ($fails)"
exit 1
