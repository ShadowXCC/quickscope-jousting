#!/usr/bin/env bash
# M3 round check: a host and a client ride a full round to a kill as separate
# processes over a deliberately bad link, then check that both of them agree
# about what happened.
#
# This is M3's done-when, automated. tools/shot_check.sh switches the economy
# and the damage model off so it can measure hit registration; this one switches
# them on and asks whether a round plays - charge, cross, turn, re-arm, close
# again - and ends with a kill both peers agree on.
#
#   tools/round_check.sh                     # 80 ms rtt, 5% loss, 1 round a pass
#   ROUNDS=3 tools/round_check.sh            # the default match, which ends sooner
#   DELAY=0 LOSS=0 tools/round_check.sh      # clean loopback, for comparison
#   AMMO=carry tools/round_check.sh          # the carrying drip instead
#   AMMO=strict tools/round_check.sh         # the drip, emptied at every turn
#   DELAY=125 tools/round_check.sh           # 250 ms rtt, the rewind cap
#
# The drip rules need a longer run than the default: they let a rider spend
# up to five rounds in one approach, and three hits on a horse take 60% off its speed,
# so the rest of the round is ridden at half the closing rate. Use
# TICKS=9000 with AMMO=carry or AMMO=strict.
#
# DELAY is one way, per end, so the round trip is twice it - matching
# tools/ride_check.sh, tools/shot_check.sh and tools/net_sim.py.
set -uo pipefail

# [b]Every Godot and proxy this check starts, killed however we leave[/b] -
# a clean finish, a failure, an outer timeout or Ctrl-C. An interrupted run used
# to leave headless processes holding the fixed ports below, and the next run
# then failed for a reason that looks nothing like the cause (v0.13.2).
#
# Direct children are all of them: tools/godot.sh ends in exec, so the engine is
# this script's own child rather than a grandchild, and `timeout` forwards the
# signal to what it wraps.
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCENE="res://tests/net/round_check.tscn"
PORT="${PORT:-47930}"
DELAY="${DELAY:-40}"
JITTER="${JITTER:-8}"
LOSS="${LOSS:-5}"
SEED="${SEED:-20261106}"
TICKS="${TICKS:-4800}"
TIMEOUT="${TIMEOUT:-240}"
FPS="${FPS:-60}"
AMMO="${AMMO:-}"
# One round a pass by default, which is what forces a round to need more than
# one pass: a torso hit wounds, and the second wound kills. With the standard five
# a pass the kill lands on the first charge and the turnaround is never ridden.
ROUNDS="${ROUNDS:-1}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"

server_args=(--server "--port=$PORT" "--ticks=$TICKS" "--timeout=$TIMEOUT" "--fps=$FPS" "--seed=$SEED")
client_args=(--client "--port=$PORT" "--ticks=$TICKS" "--timeout=$TIMEOUT" "--fps=$FPS" "--seed=$SEED")
server_args+=("--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS" "--rounds=$ROUNDS")
client_args+=("--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS" "--rounds=$ROUNDS")

if [[ -n "$AMMO" ]]; then
	# Only the host's choice counts - it broadcasts the rules - but both ends
	# are told so the client's report names the match it thought it was in.
	server_args+=("--ammo=$AMMO")
	client_args+=("--ammo=$AMMO")
fi

rtt=$(python3 -c "print(2 * $DELAY)")
echo "== round check: ${rtt} ms rtt (${DELAY} ms each way), ${JITTER} ms jitter, ${LOSS}% loss"
echo "   rules: ammo ${AMMO:-fixed (default)}, $ROUNDS round(s) a pass"
echo "   up to $TICKS ticks at $FPS fps; logs in $OUT"

"$ROOT/tools/godot.sh" --headless "$SCENE" -- "${server_args[@]}" >"$OUT/server.log" 2>&1 &
server_pid=$!

# Give the listen socket a moment before the client dials in.
sleep 2

"$ROOT/tools/godot.sh" --headless "$SCENE" -- "${client_args[@]}" >"$OUT/client.log" 2>&1 &
client_pid=$!

wait $client_pid; client_rc=$?
wait $server_pid; server_rc=$?

field() { grep -m1 "^ROUND $2=" "$OUT/$1.log" | cut -d= -f2-; }

echo
echo "-- the round, as the server saw it --"
grep -E "^ROUND phase" "$OUT/server.log" | sed 's/^ROUND phase /   /' | head -24
echo
for role in server client; do
	echo "-- $role --"
	grep -E "^\[net|^\[sim|ERROR|SCRIPT ERROR" "$OUT/$role.log" | head -20
done

fails=0
note() { echo "   $1"; }
bad() { echo "FAIL $1"; fails=$((fails+1)); }

echo
echo "== the round"
for role in server client; do
	note "$role: $(field "$role" passes) passes, $(field "$role" rounds_ended) round(s) ended, score $(field "$role" wins_a):$(field "$role" wins_b)"
	note "$role: $(field "$role" fired) fired, $(field "$role" hits_applied) hits applied, $(field "$role" kills) kill(s), $(field "$role" dry) refused for an empty chamber"
	note "$role: outcomes $(field "$role" outcomes)"
done
note "pass ladder, as measured: $(field server gaps)"

echo
echo "== did both peers play the same match"
t=$(field client timeline_disagreements); s=$(field client side_disagreements); c=$(field client compared)
if [[ -z "$c" || "$c" == "0" ]]; then
	bad "the client never compared its account with the host's"
elif [[ "${t:-1}" != "0" ]]; then
	bad "client: $t of $c sample ticks disagreed about the phase, pass or round"
elif [[ "${s:-1}" != "0" ]]; then
	bad "client: $s of $c sample ticks disagreed about which side of the tilt a rider was on, away from any swap"
else
	lag=$(field client side_lagging)
	note "client: all $c sample ticks agreed with the host on phase, pass and round"
	if [[ "${lag:-0}" != "0" ]]; then
		note "client: ${lag} of them had a rider's side in flight - a remote rider's side arrives with its distance, so it is a tick or two behind at a swap"
	else
		note "client: and on both riders' sides at every one of them"
	fi
fi

echo
echo "== hit registration, with the economy and the damage model switched on"
for role in server client; do
	d=$(field "$role" diverged)
	if [[ -z "$d" ]]; then
		bad "$role reported no divergence count at all"
	elif [[ "$d" != "0" ]]; then
		bad "$role: $d shots were resolved differently from what it predicted"
	else
		note "$role: no divergences"
	fi
done

echo
echo "== the economy"
for role in server client; do
	lo=$(field "$role" ammo_low); hi=$(field "$role" ammo_high)
	note "$role: ammunition stayed between $lo and $hi"
done

echo
echo "== in-engine checks"
[[ "$(field server result)" == "PASS" ]] || bad "server: $(grep '^ROUND FAIL' "$OUT/server.log" | sed 's/^ROUND FAIL //' | paste -sd'; ')"
[[ "$(field client result)" == "PASS" ]] || bad "client: $(grep '^ROUND FAIL' "$OUT/client.log" | sed 's/^ROUND FAIL //' | paste -sd'; ')"
[[ $server_rc -eq 0 ]] || bad "server exited $server_rc"
[[ $client_rc -eq 0 ]] || bad "client exited $client_rc"
if grep -qE "SCRIPT ERROR|Parse Error" "$OUT/server.log" "$OUT/client.log"; then
	bad "script errors in the logs"
	grep -hE "SCRIPT ERROR|Parse Error" "$OUT/server.log" "$OUT/client.log" | head -5 | sed 's/^/     /'
fi

echo
if [[ $fails -eq 0 ]]; then
	echo "== ROUND CHECK PASS (${rtt} ms rtt, ${LOSS}% loss, ammo ${AMMO:-fixed})"
	exit 0
fi
echo "== ROUND CHECK FAIL ($fails problems); logs in $OUT"
exit 1
