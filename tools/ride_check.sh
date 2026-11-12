#!/usr/bin/env bash
# M1 ride check: run a host and a client as separate processes over a
# deliberately bad link, then check that both ended up believing the same thing.
#
# This is M1's done-when, automated. The default settings are the milestone's
# own condition - 80 ms round trip, 5% loss - because that is the number
# docs/DESIGN.md commits to.
#
#   tools/ride_check.sh                  # 80 ms rtt, 5% loss
#   DELAY=0 LOSS=0 tools/ride_check.sh   # clean loopback, for comparison
#   DELAY=125 LOSS=5 tools/ride_check.sh # 250 ms rtt, the lag-comp window cap
#   PROXY=1 tools/ride_check.sh          # impair below ENet instead (see below)
#
# DELAY is one way, per end, so the round trip is twice it. That matches
# tools/net_sim.py and is what LatencyPeer documents.
#
# PROXY=1 routes the client through tools/net_sim.py instead of using the
# in-engine wrapper. Slower to set up but strictly more honest: it sits below
# ENet, so reliable packets are really lost and really retransmitted, and the
# delay is not quantised to a frame. Use it when a number has to be exact.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCENE="res://tests/net/ride_check.tscn"
PORT="${PORT:-47910}"
DELAY="${DELAY:-40}"
JITTER="${JITTER:-8}"
LOSS="${LOSS:-5}"
SEED="${SEED:-20261105}"
TICKS="${TICKS:-900}"
SETTLE="${SETTLE:-180}"
TIMEOUT="${TIMEOUT:-120}"
FPS="${FPS:-60}"
PROXY="${PROXY:-0}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"

proxy_pid=""
# The proxy by name, and everything else by parentage: this used to kill only
# the proxy, so an interrupted run left both headless Godots holding the port
# (v0.13.2). See the note in tools/round_check.sh.
cleanup() {
	[[ -n "$proxy_pid" ]] && kill "$proxy_pid" 2>/dev/null
	pkill -P $$ >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

# Both ends of the in-engine wrapper, or neither: the link has to be symmetric.
server_args=(--server "--port=$PORT" "--ticks=$TICKS" "--settle=$SETTLE" "--timeout=$TIMEOUT" "--fps=$FPS" "--seed=$SEED")
client_args=(--client "--ticks=$TICKS" "--settle=$SETTLE" "--timeout=$TIMEOUT" "--fps=$FPS" "--seed=$SEED")

if [[ "$PROXY" == "1" ]]; then
	PROXY_PORT="${PROXY_PORT:-$((PORT + 10))}"
	echo "== net_sim proxy: UDP $PROXY_PORT -> 127.0.0.1:$PORT, ${DELAY} ms each way, ${JITTER} ms jitter, ${LOSS}% loss"
	python3 -I "$ROOT/tools/net_sim.py" --listen "$PROXY_PORT" --to "127.0.0.1:$PORT" \
		--delay "$DELAY" --jitter "$JITTER" --loss "$LOSS" --seed "$SEED" --stats 5 \
		>"$OUT/proxy.log" 2>&1 &
	proxy_pid=$!
	sleep 0.5
	# The engine link is left clean; the proxy is doing the impairing. Both
	# directions of the client's traffic go through it, so DELAY is still
	# one-way and the round trip is still twice it.
	client_args+=("--port=$PROXY_PORT")
	link_label="net_sim proxy, below ENet"
else
	server_args+=("--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS")
	client_args+=("--port=$PORT" "--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS")
	link_label="in-engine LatencyPeer, above ENet"
fi

rtt=$(python3 -c "print(2 * $DELAY)")
echo "== ride check: ${rtt} ms rtt (${DELAY} ms each way), ${JITTER} ms jitter, ${LOSS}% loss"
echo "   link: $link_label"
echo "   $TICKS ticks at $FPS fps, last $SETTLE with input zeroed; logs in $OUT"

"$ROOT/tools/godot.sh" --headless "$SCENE" -- "${server_args[@]}" >"$OUT/server.log" 2>&1 &
server_pid=$!

# Give the listen socket a moment before the client dials in.
sleep 2

"$ROOT/tools/godot.sh" --headless "$SCENE" -- "${client_args[@]}" >"$OUT/client.log" 2>&1 &
client_pid=$!

wait $client_pid; client_rc=$?
wait $server_pid; server_rc=$?

field() { grep -m1 "^RIDE $2=" "$OUT/$1.log" | cut -d= -f2; }

echo
echo "-- server log --"; grep -E "^\[net|^\[sim|^\[ride|^RIDE|ERROR|SCRIPT ERROR" "$OUT/server.log" | head -40
echo
echo "-- client log --"; grep -E "^\[net|^\[sim|^\[ride|^RIDE|ERROR|SCRIPT ERROR" "$OUT/client.log" | head -40

fails=0
note() { echo "   $1"; }
bad() { echo "FAIL $1"; fails=$((fails+1)); }

close() { # $1 label, $2 server value, $3 client value, $4 tolerance
	if [[ -z "$2" || -z "$3" ]]; then
		bad "$1: missing (server='$2' client='$3')"
		return
	fi
	local d
	d=$(python3 -c "print('%.4f' % abs($2 - $3))")
	if python3 -c "import sys; sys.exit(0 if abs($2 - $3) <= $4 else 1)"; then
		note "$1 agrees: server=$2 client=$3 (delta $d, tolerance $4)"
	else
		bad "$1 diverged: server=$2 client=$3 (delta $d, tolerance $4)"
	fi
}

echo
echo "== cross-process agreement"
# Input is zeroed for the settle, so lean, weave and speed are at exact fixed
# points by the end: any disagreement about them is real divergence. Distance
# is still growing, so it gets a tolerance derived from the link - the client's
# view of the remote rider is legitimately a round trip plus the display offset
# behind, which at full gallop is real distance.
tol_distance=$(python3 -c "print('%.3f' % (18.0 * ($rtt/1000.0 + 0.2)))")
for lane in a b; do
	close "lane_${lane} lean"   "$(field server "${lane}_lean")" "$(field client "${lane}_lean")" 0.001
	close "lane_${lane} weave"  "$(field server "${lane}_lat")"  "$(field client "${lane}_lat")"  0.001
	close "lane_${lane} speed"  "$(field server "${lane}_v")"    "$(field client "${lane}_v")"    0.001
	close "lane_${lane} aim"    "$(field server "${lane}_ay")"   "$(field client "${lane}_ay")"   0.001
	close "lane_${lane} ridden" "$(field server "${lane}_d")"    "$(field client "${lane}_d")"    "$tol_distance"
done

echo
echo "== lane assignment"
# Peer ids are random in Godot 4.7, so the only thing worth asserting is that
# both processes agree on who rides what, and that the two lanes went to
# different peers.
for lane in a b; do
	s=$(field server "${lane}_peer"); c=$(field client "${lane}_peer")
	if [[ -z "$s" || "$s" != "$c" ]]; then
		bad "lane_${lane} owner: server='$s' client='$c'"
	elif [[ "$s" == "0" ]]; then
		bad "lane_${lane} was never claimed"
	else
		note "lane_${lane} -> peer $s on both"
	fi
done
if [[ "$(field server a_peer)" == "$(field server b_peer)" ]]; then
	bad "both lanes went to the same peer"
fi

echo
echo "== ride quality"
# How far a rider's displayed position ever moved in one frame beyond what it
# could have ridden. Negative means it never even kept up with a flat-out
# gallop, which is normal; what matters is how far above zero it ever got.
for lane in a b; do
	for role in server client; do
		e=$(field "$role" "${lane}_excess")
		j=$(field "$role" "${lane}_jumps")
		[[ -n "$e" ]] && note "lane_${lane} on the $role: ${j:-?} jumped frames, worst was ${e} m beyond what it could ride"
	done
done

resims=0
for role in server client; do
	for lane in a b; do
		n=$(field "$role" "${lane}_resim")
		[[ -n "$n" ]] && resims=$((resims + n))
	done
done
# netfox's input_delay timestamps input 2 ticks ahead, which at 60 Hz covers a
# one-way delay of about 33 ms. Below that, input arrives in time and no
# resimulation is the system working rather than a gap in the test. Above it,
# input must sometimes be late, and a run that resimulates nothing has not
# exercised rollback at all - the thing M0 could not cover.
if python3 -c "import sys; sys.exit(0 if $DELAY > 34 else 1)"; then
	if [[ $resims -gt 0 ]]; then
		note "rollback resimulated $resims ticks across both peers"
	else
		bad "no resimulation anywhere at ${DELAY} ms one-way: rollback did not engage"
	fi
else
	note "resimulated $resims ticks (at ${DELAY} ms one-way the input delay covers the latency, so little or none is expected)"
fi

for role in server client; do
	d=$(field "$role" dropped); s=$(field "$role" sent)
	[[ -n "$d" ]] && note "$role dropped $d of $((d + s)) outgoing packets"
done
if [[ -f "$OUT/proxy.log" ]]; then
	echo "   proxy:"; grep -E "up |down " "$OUT/proxy.log" | tail -2 | sed 's/^/     /'
fi

echo
echo "== in-engine checks"
[[ "$(field server result)" == "PASS" ]] || bad "server: $(grep '^RIDE FAIL' "$OUT/server.log" | sed 's/^RIDE FAIL //' | paste -sd'; ')"
[[ "$(field client result)" == "PASS" ]] || bad "client: $(grep '^RIDE FAIL' "$OUT/client.log" | sed 's/^RIDE FAIL //' | paste -sd'; ')"
[[ $server_rc -eq 0 ]] || bad "server exited $server_rc"
[[ $client_rc -eq 0 ]] || bad "client exited $client_rc"
if grep -qE "SCRIPT ERROR|Parse Error" "$OUT/server.log" "$OUT/client.log"; then
	bad "script errors in the logs"
	grep -hE "SCRIPT ERROR|Parse Error" "$OUT/server.log" "$OUT/client.log" | head -5 | sed 's/^/     /'
fi

echo
if [[ $fails -eq 0 ]]; then
	echo "== RIDE CHECK PASS (${rtt} ms rtt, ${LOSS}% loss, $link_label)"
	exit 0
fi
echo "== RIDE CHECK FAIL ($fails problems); logs in $OUT"
exit 1
