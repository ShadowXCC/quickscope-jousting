#!/usr/bin/env bash
# M0 netfox spike: run a server and a client as separate processes over real
# ENet, then check that both ended up believing the same thing.
#
# Exits 0 if netfox is usable on the pinned Godot, 1 if it is not.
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
SCENE="res://tests/spike/netfox_spike.tscn"
PORT="${PORT:-47990}"
TICKS="${TICKS:-240}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"

echo "== netfox spike: port $PORT, $TICKS ticks, logs in $OUT"

"$ROOT/tools/godot.sh" --headless "$SCENE" -- --server --port="$PORT" --ticks="$TICKS" \
	>"$OUT/server.log" 2>&1 &
server_pid=$!

# Give the listen socket a moment before the client dials in.
sleep 2

"$ROOT/tools/godot.sh" --headless "$SCENE" -- --client --port="$PORT" --ticks="$TICKS" \
	>"$OUT/client.log" 2>&1 &
client_pid=$!

wait $client_pid; client_rc=$?
wait $server_pid; server_rc=$?

field() { grep -m1 "^SPIKE $2=" "$OUT/$1.log" | cut -d= -f2; }

echo
echo "-- server log --"; grep -E "^\[spike|^SPIKE|ERROR|SCRIPT ERROR" "$OUT/server.log" | head -40
echo
echo "-- client log --"; grep -E "^\[spike|^SPIKE|ERROR|SCRIPT ERROR" "$OUT/client.log" | head -40

fails=0
note() { echo "   $1"; }
bad() { echo "FAIL $1"; fails=$((fails+1)); }

echo
echo "== cross-process agreement"
for rider in a b; do
	s=$(field server "rider_${rider}_x")
	c=$(field client "rider_${rider}_x")
	if [[ -z "$s" || -z "$c" ]]; then
		bad "rider_$rider: missing position (server='$s' client='$c')"
		continue
	fi
	# Both sides simulate the same input; they should land within a tick of travel
	# (SPEED 10 m/s at 60 Hz = 0.167 m), with slack for interpolation offset.
	d=$(python3 -c "print(abs($s - $c))")
	if python3 -c "import sys; sys.exit(0 if abs($s - $c) <= 1.0 else 1)"; then
		note "rider_$rider agrees: server=$s client=$c (delta $d)"
	else
		bad "rider_$rider diverged: server=$s client=$c (delta $d)"
	fi
done

[[ "$(field server result)" == "PASS" ]] || bad "server checks: $(grep '^SPIKE FAIL' "$OUT/server.log" | sed 's/^SPIKE FAIL //' | paste -sd'; ')"
[[ "$(field client result)" == "PASS" ]] || bad "client checks: $(grep '^SPIKE FAIL' "$OUT/client.log" | sed 's/^SPIKE FAIL //' | paste -sd'; ')"
[[ $server_rc -eq 0 ]] || bad "server exited $server_rc"
[[ $client_rc -eq 0 ]] || bad "client exited $client_rc"

# Rollback has to have actually resimulated somewhere, or netfox is just
# playing ticks forward and we are not getting what we depend on it for.
resims=0
for role in server client; do
	for r in a b; do
		n=$(field "$role" "resim_$r")
		[[ -n "$n" ]] && resims=$((resims + n))
	done
done
# Resimulation only happens when input arrives too late to be applied in time.
# Over loopback it usually does not, so this is reported rather than required;
# deterministic rollback coverage needs DebugLatencyTransport (M1).
if [[ $resims -gt 0 ]]; then
	note "rollback resimulated $resims ticks across both peers"
else
	note "no resimulation needed this run (loopback was fast enough)"
fi

if grep -qE "SCRIPT ERROR|Parse Error" "$OUT/server.log" "$OUT/client.log"; then
	bad "script errors in the logs"
fi

echo
if [[ $fails -eq 0 ]]; then
	echo "== SPIKE PASS: netfox works on $("$ROOT/tools/godot.sh" --headless --version)"
	exit 0
fi
echo "== SPIKE FAIL ($fails problems)"
exit 1
