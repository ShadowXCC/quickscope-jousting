#!/usr/bin/env bash
# M4 match check: a host and a client play a first-to-3 match to its end as
# separate processes over a deliberately bad link, ask for a rematch, and then
# check that both of them agree about everything that happened.
#
# This is M4's done-when, automated. tools/round_check.sh plays one round and
# asks whether it resolves; this one strings rounds together and asks the
# questions that only exist at that scale: does the match stop, do both peers
# stop at the same tick with the same winner, does nothing further happen
# afterwards, and does a rematch put the score back on both ends.
#
#   tools/match_check.sh                     # 80 ms rtt, 5% loss, first to 3
#   WINS=1 tools/match_check.sh              # one round, for a quick pass
#   DELAY=0 LOSS=0 tools/match_check.sh      # clean loopback, for comparison
#   DELAY=125 tools/match_check.sh           # 250 ms rtt, the top of the sweep
#   AMMO=carry tools/match_check.sh          # the carrying drip instead
#   NO_REMATCH=1 tools/match_check.sh        # stop at the scoreboard
#
# Five rounds a pass (the standard since v0.20.2) and the aim on the head throughout, which is the opposite
# of tools/round_check.sh: there the point is that a round survives a
# turnaround, here it is that five rounds fit in one run.
#
# DELAY is one way, per end, so the round trip is twice it - matching every
# other check in this directory.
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
SCENE="res://tests/net/match_check.tscn"
PORT="${PORT:-47940}"
DELAY="${DELAY:-40}"
JITTER="${JITTER:-8}"
LOSS="${LOSS:-5}"
SEED="${SEED:-20261106}"
TICKS="${TICKS:-6000}"
TIMEOUT="${TIMEOUT:-300}"
FPS="${FPS:-60}"
AMMO="${AMMO:-}"
WINS="${WINS:-3}"
ROUNDS="${ROUNDS:-5}"
NO_REMATCH="${NO_REMATCH:-0}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"

common=("--port=$PORT" "--ticks=$TICKS" "--timeout=$TIMEOUT" "--fps=$FPS" "--seed=$SEED"
	"--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS" "--wins=$WINS" "--rounds=$ROUNDS")
[[ -n "$AMMO" ]] && common+=("--ammo=$AMMO")
[[ "$NO_REMATCH" == "1" ]] && common+=("--no-rematch")

server_args=(--server "${common[@]}")
client_args=(--client "${common[@]}")

rtt=$(python3 -c "print(2 * $DELAY)")
echo "== match check: ${rtt} ms rtt (${DELAY} ms each way), ${JITTER} ms jitter, ${LOSS}% loss"
echo "   rules: first to $WINS, ammo ${AMMO:-fixed (default)}, $ROUNDS round(s) a pass"
echo "   rematch: $([[ "$NO_REMATCH" == "1" ]] && echo no || echo yes); up to $TICKS ticks at $FPS fps; logs in $OUT"

"$ROOT/tools/godot.sh" --headless "$SCENE" -- "${server_args[@]}" >"$OUT/server.log" 2>&1 &
server_pid=$!

# Give the listen socket a moment before the client dials in.
sleep 2

"$ROOT/tools/godot.sh" --headless "$SCENE" -- "${client_args[@]}" >"$OUT/client.log" 2>&1 &
client_pid=$!

wait $client_pid; client_rc=$?
wait $server_pid; server_rc=$?

field() { grep -m1 "^MATCH $2=" "$OUT/$1.log" | cut -d= -f2-; }

echo
echo "-- the match, as the server saw it --"
grep -E "^MATCH phase" "$OUT/server.log" | sed 's/^MATCH phase /   /' | tail -14
echo
echo "-- rounds, as [winner lane, A, B] --"
echo "   server: $(field server results)"
echo "   client: $(field client results)"

fails=0
note() { echo "   $1"; }
bad() { echo "FAIL $1"; fails=$((fails+1)); }

echo
echo "== the match"
for role in server client; do
	note "$role: $(field "$role" rounds_ended) round(s) ended of $(field "$role" rounds_to_win) needed, final $(field "$role" wins_a):$(field "$role" wins_b)"
	note "$role: match ended $(field "$role" matches_ended) time(s) at tick $(field "$role" match_end_tick), $(field "$role" rounds_after_the_match) round(s) started after it"
	note "$role: $(field "$role" fired) fired, $(field "$role" kills) kill(s), outcomes $(field "$role" outcomes)"
done

echo
echo "== did both peers end the same match"
sa=$(field server wins_a); sb=$(field server wins_b)
ca=$(field client wins_a); cb=$(field client wins_b)
if [[ -z "$sa" || -z "$ca" ]]; then
	bad "a peer reported no score at all"
elif [[ "$sa" != "$ca" || "$sb" != "$cb" ]]; then
	bad "final scores differ: server $sa:$sb, client $ca:$cb"
else
	note "both ended at $sa:$sb"
fi
st=$(field server match_end_tick); ct=$(field client match_end_tick)
if [[ -n "$st" && -n "$ct" && "$st" != "-1" && "$ct" != "-1" ]]; then
	# Both derive the end from the same timeline entry, so the ticks are equal,
	# not merely close. A difference would mean one peer stopped riding while
	# the other was still being shot at.
	if [[ "$st" != "$ct" ]]; then
		bad "the match ended on tick $st for the server and $ct for the client"
	else
		note "both stopped on tick $st"
	fi
fi

echo
echo "== the rematch"
if [[ "$NO_REMATCH" == "1" ]]; then
	note "not asked for"
else
	for role in server client; do
		if [[ "$(field "$role" saw_reset)" != "1" ]]; then
			bad "$role never saw the score put back to nothing"
		else
			note "$role: score reset, fresh round on the line at tick $(field "$role" rematch_round_tick)"
		fi
	done
fi

echo
echo "== agreement, tick by tick"
t=$(field client timeline_disagreements); s=$(field client score_disagreements); c=$(field client compared)
if [[ -z "$c" || "$c" == "0" ]]; then
	bad "the client never compared its account with the host's"
elif [[ "${t:-1}" != "0" ]]; then
	bad "client: $t of $c sample ticks disagreed about the phase, pass or round"
elif [[ "${s:-1}" != "0" ]]; then
	bad "client: $s of $c sample ticks disagreed about the score"
else
	lag=$(field client score_lagging)
	note "client: all $c sample ticks agreed with the host on phase, pass and round"
	if [[ "${lag:-0}" != "0" ]]; then
		note "client: ${lag} of them had a round result in flight - the score travels as a message, so it lands a part of a round trip late"
	else
		note "client: and on the score at every one of them"
	fi
fi

echo
echo "== hit registration, across a whole match"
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
echo "== in-engine checks"
[[ "$(field server result)" == "PASS" ]] || bad "server: $(grep '^MATCH FAIL' "$OUT/server.log" | sed 's/^MATCH FAIL //' | paste -sd'; ')"
[[ "$(field client result)" == "PASS" ]] || bad "client: $(grep '^MATCH FAIL' "$OUT/client.log" | sed 's/^MATCH FAIL //' | paste -sd'; ')"
[[ $server_rc -eq 0 ]] || bad "server exited $server_rc"
[[ $client_rc -eq 0 ]] || bad "client exited $client_rc"
if grep -qE "SCRIPT ERROR|Parse Error" "$OUT/server.log" "$OUT/client.log"; then
	bad "script errors in the logs"
	grep -hE "SCRIPT ERROR|Parse Error" "$OUT/server.log" "$OUT/client.log" | head -5 | sed 's/^/     /'
fi

echo
if [[ $fails -eq 0 ]]; then
	echo "== MATCH CHECK PASS (first to $WINS at ${rtt} ms rtt, ${LOSS}% loss)"
	exit 0
fi
echo "== MATCH CHECK FAIL ($fails problems); logs in $OUT"
exit 1
