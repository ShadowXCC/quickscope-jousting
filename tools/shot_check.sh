#!/usr/bin/env bash
# M2 shot check: a host and a client quickscope each other as separate processes
# over a deliberately bad link, then check that the host resolved every round
# the way the shooter did.
#
# This is M2's done-when, automated. The default settings are the milestone's
# own condition - 80 ms round trip, 5% loss - because that is the number
# docs/DESIGN.md commits to.
#
#   tools/shot_check.sh                   # 80 ms rtt, 5% loss
#   DELAY=0 LOSS=0 tools/shot_check.sh    # clean loopback, for comparison
#   DELAY=125 tools/shot_check.sh         # 250 ms rtt, the lag-comp window cap
#   CLAMP=1 DELAY=300 tools/shot_check.sh # 600 ms rtt: the rewind must be cut
#   PROXY=1 tools/shot_check.sh           # impair below ENet instead
#
# DELAY is one way, per end, so the round trip is twice it - matching
# tools/ride_check.sh and tools/net_sim.py.
#
# CLAMP=1 inverts one assertion: instead of requiring that no rewind was
# clamped, it requires that some were. A shooter's view time trails the host by
# about its one-way delay, so clamping needs a one-way delay past the 250 ms
# window - which no latency in the design's own sweep reaches. That case exists
# because an untested bound is not a bound.
#
# It also passes --clamping to both peers, which relaxes one check: the floor on
# how many shots must find a rider, since the clamp turns hits into misses on
# purpose. Everything else is asserted there too, including the headline - no
# shot diverges for any reason but the clamp.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCENE="res://tests/net/shot_check.tscn"
PORT="${PORT:-47920}"
DELAY="${DELAY:-40}"
JITTER="${JITTER:-8}"
LOSS="${LOSS:-5}"
SEED="${SEED:-20261106}"
TICKS="${TICKS:-900}"
TIMEOUT="${TIMEOUT:-120}"
FPS="${FPS:-60}"
PROXY="${PROXY:-0}"
CLAMP="${CLAMP:-0}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"

proxy_pid=""
cleanup() { [[ -n "$proxy_pid" ]] && kill "$proxy_pid" 2>/dev/null; }
trap cleanup EXIT

server_args=(--server "--port=$PORT" "--ticks=$TICKS" "--timeout=$TIMEOUT" "--fps=$FPS" "--seed=$SEED")
client_args=(--client "--ticks=$TICKS" "--timeout=$TIMEOUT" "--fps=$FPS" "--seed=$SEED")

if [[ "$CLAMP" == "1" ]]; then
	# Tell both ends this run is past the rewind window, so the checks the
	# clamp legitimately breaks are relaxed and the one that must still hold -
	# no unexplained divergence - is not.
	server_args+=(--clamping)
	client_args+=(--clamping)
fi

if [[ "$PROXY" == "1" ]]; then
	PROXY_PORT="${PROXY_PORT:-$((PORT + 10))}"
	echo "== net_sim proxy: UDP $PROXY_PORT -> 127.0.0.1:$PORT, ${DELAY} ms each way, ${JITTER} ms jitter, ${LOSS}% loss"
	python3 -I "$ROOT/tools/net_sim.py" --listen "$PROXY_PORT" --to "127.0.0.1:$PORT" \
		--delay "$DELAY" --jitter "$JITTER" --loss "$LOSS" --seed "$SEED" --stats 5 \
		>"$OUT/proxy.log" 2>&1 &
	proxy_pid=$!
	sleep 0.5
	client_args+=("--port=$PROXY_PORT")
	link_label="net_sim proxy, below ENet"
else
	server_args+=("--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS")
	client_args+=("--port=$PORT" "--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS")
	link_label="in-engine LatencyPeer, above ENet"
fi

rtt=$(python3 -c "print(2 * $DELAY)")
echo "== shot check: ${rtt} ms rtt (${DELAY} ms each way), ${JITTER} ms jitter, ${LOSS}% loss"
echo "   link: $link_label"
echo "   $TICKS ticks at $FPS fps, quickscoping every 66; logs in $OUT"

"$ROOT/tools/godot.sh" --headless "$SCENE" -- "${server_args[@]}" >"$OUT/server.log" 2>&1 &
server_pid=$!

# Give the listen socket a moment before the client dials in.
sleep 2

"$ROOT/tools/godot.sh" --headless "$SCENE" -- "${client_args[@]}" >"$OUT/client.log" 2>&1 &
client_pid=$!

wait $client_pid; client_rc=$?
wait $server_pid; server_rc=$?

field() { grep -m1 "^SHOT $2=" "$OUT/$1.log" | cut -d= -f2; }

echo
echo "-- server log --"; grep -E "^\[net|^\[sim|^\[shot|^SHOT|ERROR|SCRIPT ERROR" "$OUT/server.log" | head -40
echo
echo "-- client log --"; grep -E "^\[net|^\[sim|^\[shot|^SHOT|ERROR|SCRIPT ERROR" "$OUT/client.log" | head -40

fails=0
note() { echo "   $1"; }
bad() { echo "FAIL $1"; fails=$((fails+1)); }

echo
echo "== what each peer fired and what came back"
for role in server client; do
	note "$role: $(field "$role" fired) fired, $(field "$role" resolved) resolved, $(field "$role" rider_hits) found a rider, hits from $(field "$role" nearest) m to $(field "$role" furthest) m"
	note "$role: zones $(field "$role" zones)"
	r=$(field "$role" claims_refused)
	[[ -n "$r" && "$r" != "0" ]] && note "$role: refused $r of the shooters' accounts of their own state"
	l=$(field "$role" too_late)
	[[ -n "$l" && "$l" != "0" ]] && note "$role: $l shots arrived too late to resolve at all"
done

echo
echo "== agreement"
# The headline: a shot the shooter predicted one way and the host resolved
# another. Only a clamped rewind licenses one, because there the host
# deliberately looked at a newer target than the shooter saw.
for role in server client; do
	d=$(field "$role" diverged); k=$(field "$role" clamp_diverged); c=$(field "$role" clamped)
	if [[ -z "$d" ]]; then
		bad "$role reported no divergence count at all"
	elif [[ "$d" -gt 0 ]]; then
		bad "$role: $d shots were resolved differently from what it predicted"
	else
		note "$role: no unexplained divergences ($c clamped rewinds, ${k:-0} of which disagreed)"
	fi
done

# Both peers see every resolution, so they must have seen the same number.
s=$(field server resolved); c=$(field client resolved)
if [[ -n "$s" && -n "$c" ]]; then
	# One peer can finish a tick or two before the other, so allow a single
	# in-flight shot either way rather than demanding exact equality.
	if (( s > c + 2 || c > s + 2 )); then
		bad "resolutions disagree: server saw $s, client saw $c"
	else
		note "both peers saw the same shots resolve (server $s, client $c)"
	fi
fi

echo
echo "== the shooter's account of its own state"
# A shooter's state at its own fire tick is not yet knowable to the host, so it
# is reported and bounded by how far it could have changed in the ticks the host
# is short. The gap grows with latency by design; the overshoot past the bound
# has to be zero.
m=$(field server origin_mismatch); x=$(field server origin_excess)
[[ -n "$m" ]] && note "worst gap between a shooter's reported origin and the host's newest: $m m"
if [[ -n "$x" ]] && python3 -c "import sys; sys.exit(0 if $x > 0.0 else 1)"; then
	bad "a claim overshot its bound by $x m"
else
	note "every claim was inside its bound (overshoot ${x:-0} m)"
fi

echo
echo "== the rewind window"
for role in server client; do
	cl=$(field "$role" clamped)
	if [[ "$CLAMP" == "1" ]]; then
		if [[ "${cl:-0}" -gt 0 ]]; then
			note "$role: $cl rewinds cut short at the 250 ms window, as a ${rtt} ms link must produce"
		elif [[ "$role" == "client" ]]; then
			bad "no rewind was clamped at ${rtt} ms rtt: the window cap did not engage"
		fi
	else
		if [[ "${cl:-0}" -gt 0 ]]; then
			bad "$role clamped $cl rewinds at ${rtt} ms rtt, which should be inside the window"
		fi
	fi
done

echo
echo "== in-engine checks"
[[ "$(field server result)" == "PASS" ]] || bad "server: $(grep '^SHOT FAIL' "$OUT/server.log" | sed 's/^SHOT FAIL //' | paste -sd'; ')"
[[ "$(field client result)" == "PASS" ]] || bad "client: $(grep '^SHOT FAIL' "$OUT/client.log" | sed 's/^SHOT FAIL //' | paste -sd'; ')"
[[ $server_rc -eq 0 ]] || bad "server exited $server_rc"
[[ $client_rc -eq 0 ]] || bad "client exited $client_rc"
if grep -qE "SCRIPT ERROR|Parse Error" "$OUT/server.log" "$OUT/client.log"; then
	bad "script errors in the logs"
	grep -hE "SCRIPT ERROR|Parse Error" "$OUT/server.log" "$OUT/client.log" | head -5 | sed 's/^/     /'
fi

echo
if [[ $fails -eq 0 ]]; then
	echo "== SHOT CHECK PASS (${rtt} ms rtt, ${LOSS}% loss, $link_label)"
	exit 0
fi
echo "== SHOT CHECK FAIL ($fails problems); logs in $OUT"
exit 1
