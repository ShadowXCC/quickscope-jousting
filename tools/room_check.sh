#!/usr/bin/env bash
# M15 room check: three processes meet in a lobby room found by LAN discovery, seat, chat, ready,
# ride a match, read the same results and land back in the room for a rematch; a late joiner
# spectates, is seated from the bench and then shown the door, and stays out; the host closes the
# room and everyone is sent home with "The host fled". All of it at 80 ms / 5% loss.
#
# This is M15's done-when (docs/DESIGN.md), automated. The other half of it - every tests/net
# check still passing, measured A/B against the commit before M15 - is tools/run_tests.sh, run on
# both commits.
#
#   tools/room_check.sh                    # 80 ms rtt, 5% loss, 2v2 first to 1
#   DELAY=0 LOSS=0 tools/room_check.sh     # clean loopback, for comparison
#   WINS=2 tools/room_check.sh             # a longer match
#
# Four copies of the game on one machine is also what LAN discovery is built around: Godot cannot
# share a UDP port, so the beacon announces on four (LanBeacon.PORTS) and each scout takes the
# first free one.
set -uo pipefail
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCENE="res://tests/net/room_check.tscn"
PORT="${PORT:-47950}"
DELAY="${DELAY:-40}"
JITTER="${JITTER:-8}"
LOSS="${LOSS:-5}"
SEED="${SEED:-20261113}"
TIMEOUT="${TIMEOUT:-480}"
TEAM="${TEAM:-2}"
WINS="${WINS:-1}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"

common=("--port=$PORT" "--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS" "--seed=$SEED"
	"--timeout=$TIMEOUT" "--team=$TEAM" "--wins=$WINS" "--no-discord" "--no-steam" "--mute")
rtt=$(python3 -c "print(2 * $DELAY)")
echo "== room check: ${rtt} ms rtt (${DELAY} ms each way), ${JITTER} ms jitter, ${LOSS}% loss"
echo "   rules: ${TEAM}v${TEAM}, first to $WINS; logs in $OUT"

run() {
	local name="$1" role="$2"
	"$ROOT/tools/godot.sh" --headless "$SCENE" -- "--role=$role" "--name=$name" "${common[@]}" \
		"--stats-path=$OUT/${name}_stats.json" "--settings-path=$OUT/${name}_settings.json" \
		>"$OUT/$name.log" 2>&1
}

run Hal host &
hal=$!
sleep 2
run Ann join &
ann=$!
sleep 3
run Bo join &
bo=$!

# The late joiner comes in once the first match is riding, and finds the room on the LAN too.
for _ in $(seq 1 240); do
	grep -q "^\[room\] riding" "$OUT/Hal.log" 2>/dev/null && break
	kill -0 $hal 2>/dev/null || break
	sleep 0.5
done
sleep 3
run Cy late &
cy=$!

wait $hal; hal_rc=$?
wait $ann; ann_rc=$?
wait $bo; bo_rc=$?
wait $cy; cy_rc=$?

fails=0
bad() { echo "FAIL $1"; fails=$((fails+1)); }
note() { echo "   $1"; }

echo
echo "== each process, in its own words"
for name in Hal Ann Bo Cy; do
	grep -E "^ROOM (ok|FAIL) " "$OUT/$name.log" | sed "s/^ROOM /   /"
done

echo
echo "== everybody read the same results"
digest() { grep -m1 "^ROOM results$2=" "$OUT/$1.log" | cut -d= -f2; }
for n in 1 2; do
	want=$(digest Hal "$n")
	who="Ann Bo"
	[[ "$n" == "1" ]] && who="Ann Bo Cy"
	if [[ -z "$want" ]]; then
		bad "Hal never published results for match $n"
		continue
	fi
	same=1
	for name in $who; do
		got=$(digest "$name" "$n")
		if [[ "$got" != "$want" ]]; then
			bad "$name read match $n's results as ${got:-nothing}, Hal sent $want"
			same=0
		fi
	done
	[[ $same -eq 1 ]] && note "match $n: Hal, ${who// /, } all read $want"
done
grep -m1 "^\[room\] results" "$OUT/Hal.log" >/dev/null || bad "Hal's log has no results line"

echo
echo "== the room, as the host's log has it"
grep -E "^\[room\]|^\[chat\]" "$OUT/Hal.log" | head -40 | sed 's/^/   /'

echo
echo "== in-engine checks"
for pair in "Hal:$hal_rc" "Ann:$ann_rc" "Bo:$bo_rc" "Cy:$cy_rc"; do
	name="${pair%%:*}"
	rc="${pair#*:}"
	grep -q "^ROOM ${name^^} PASS" "$OUT/$name.log" || bad "$name: $(grep '^ROOM FAIL' "$OUT/$name.log" | sed 's/^ROOM FAIL //' | paste -sd'; ')"
	[[ "$rc" -eq 0 ]] || bad "$name exited $rc"
done
if grep -qE "SCRIPT ERROR|Parse Error" "$OUT"/*.log; then
	bad "script errors in the logs"
	grep -hE "SCRIPT ERROR|Parse Error" "$OUT"/*.log | sort | uniq -c | head -8 | sed 's/^/     /'
fi
errors=$(grep -hE "^ERROR" "$OUT"/*.log | sort | uniq -c | sort -rn | head -6)
if [[ -n "$errors" ]]; then
	note "engine errors (not failures by themselves):"
	echo "$errors" | sed 's/^/     /'
fi

echo
if [[ $fails -eq 0 ]]; then
	echo "== room check: PASS (${TEAM}v${TEAM} first to $WINS at ${rtt} ms rtt, ${LOSS}% loss)"
	exit 0
fi
echo "== room check: FAIL ($fails problems); logs in $OUT"
exit 1
