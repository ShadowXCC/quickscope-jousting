#!/usr/bin/env bash
# M5 team check: four real processes, one to a chair, play a 2v2 round over a
# deliberately bad link and then compare four accounts of it.
#
# This is M5's done-when. tools/round_check.sh plays a 1v1 round and asks
# whether it resolves; this one puts two riders on each horse and asks what only
# exists then: do four peers agree about the round, does the handoff land on the
# same tick everywhere, does a round end only when a whole team is down, and is
# the plate spent exactly once.
#
#   tools/team_check.sh                      # 80 ms rtt, 5% loss
#   DELAY=0 LOSS=0 tools/team_check.sh       # clean loopback, for comparison
#   DELAY=125 tools/team_check.sh            # 250 ms rtt, the top of the sweep
#   TICKS=2400 tools/team_check.sh           # a shorter run
#   AMMO=carry tools/team_check.sh           # the carrying drip instead
#
# DELAY is one way, per end, so the round trip is twice it - matching every
# other check in this directory.
#
# Four Godot processes on one machine is a real load, so the default run is
# longer in ticks and more patient in wall clock than the two-process checks.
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
SCENE="res://tests/net/team_check.tscn"
PORT="${PORT:-47970}"
DELAY="${DELAY:-40}"
JITTER="${JITTER:-8}"
LOSS="${LOSS:-5}"
SEED="${SEED:-20261107}"
TICKS="${TICKS:-3600}"
TIMEOUT="${TIMEOUT:-300}"
FPS="${FPS:-60}"
AMMO="${AMMO:-}"
WINS="${WINS:-1}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"

common=("--port=$PORT" "--ticks=$TICKS" "--timeout=$TIMEOUT" "--fps=$FPS" "--seed=$SEED"
	"--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS" "--wins=$WINS")
[[ -n "$AMMO" ]] && common+=("--ammo=$AMMO")

# Chairs, in target-id order: lane A primary, lane A second, lane B primary,
# lane B second. The host takes A-primary; the three clients take the rest.
names=(a_primary a_second b_primary b_second)
seats=(0 1 2 3)

rtt=$(python3 -c "print(2 * $DELAY)")
echo "== team check: ${rtt} ms rtt (${DELAY} ms each way), ${JITTER} ms jitter, ${LOSS}% loss"
echo "   2v2, four processes, one to a chair; $TICKS ticks at $FPS fps"
echo "   logs in $OUT"

pids=()
"$ROOT/tools/godot.sh" --headless "$SCENE" -- --server "--seat=0" "${common[@]}" \
	>"$OUT/${names[0]}.log" 2>&1 &
pids+=($!)

# The listen socket needs a moment, and the clients are staggered so four
# processes are not all compiling shaders and handshaking on the same frame.
sleep 3
for i in 1 2 3; do
	"$ROOT/tools/godot.sh" --headless "$SCENE" -- --client "--seat=${seats[$i]}" "${common[@]}" \
		>"$OUT/${names[$i]}.log" 2>&1 &
	pids+=($!)
	sleep 1
done

rcs=()
for pid in "${pids[@]}"; do
	wait "$pid"
	rcs+=($?)
done

field() { grep -m1 "^TEAM $2=" "$OUT/$1.log" | cut -d= -f2-; }

for i in 0 1 2 3; do
	echo
	echo "-- ${names[$i]} --"
	grep -E "^\[team|^TEAM|SCRIPT ERROR" "$OUT/${names[$i]}.log" | head -24
done

problems=0
note() { echo "   $*"; }
bad() { echo "FAIL $*"; problems=$((problems + 1)); }

echo
echo "== four accounts of one round"
for i in 0 1 2 3; do
	n="${names[$i]}"
	filled=$(field "$n" filled)
	samples=$(field "$n" samples)
	if [[ -z "$filled" || "$filled" == "-1" ]]; then
		bad "$n: the arena never filled"
		continue
	fi
	note "$n: filled at tick $filled, $samples samples, $(field "$n" fired) fired, $(field "$n" kills) kill(s)"
	note "$n: outcomes $(field "$n" outcomes)  ·  score $(field "$n" wins_a):$(field "$n" wins_b)"
done

echo
echo "== did all four peers play the same round"
for i in 1 2 3; do
	n="${names[$i]}"
	d=$(field "$n" disagreed)
	g=$(field "$n" glass_disagreed)
	t=$(field "$n" death_disagreed)
	[[ "$d" == "0" ]] || bad "$n: $d sample ticks disagreed with the host"
	[[ "$g" == "0" ]] || bad "$n: $g glass readings were further from the host's than prediction explains"
	[[ "$t" == "0" ]] || bad "$n: $t deaths were dated differently from the host"
	[[ "$d" == "0" && "$g" == "0" && "$t" == "0" ]] && note \
		"$n: agreed at every sample tick ($(field "$n" side_lagging) side in flight, $(field "$n" score_lagging) score in flight, $(field "$n" glass_lagging) own glass predicted)"
done

echo
echo "== the handoff, and what ends a round"
for i in 0 1 2 3; do
	n="${names[$i]}"
	note "$n: $(field "$n" rounds) round(s) ended, $(field "$n" wipes) by a wipe, $(field "$n" deaths) death(s) seen"
done

echo
echo "== the plate"
for i in 0 1 2 3; do
	n="${names[$i]}"
	blocks=$(field "$n" shield_blocks)
	note "$n: $blocks round(s) stopped by a plate  ·  glass worst $(field "$n" glass_worst) m from the host, $(field "$n" readings) own readings"
done

echo
echo "== hit registration"
for i in 0 1 2 3; do
	n="${names[$i]}"
	dv=$(field "$n" diverged)
	cr=$(field "$n" claims_refused)
	[[ "$dv" == "0" ]] || bad "$n: $dv unexplained divergences"
	[[ "$cr" == "0" ]] || bad "$n: the host refused $cr accounts of a shooter's own state"
	[[ "$dv" == "0" && "$cr" == "0" ]] && note "$n: no unexplained divergences"
done

echo
echo "== in-engine checks"
for i in 0 1 2 3; do
	n="${names[$i]}"
	while IFS= read -r line; do
		bad "$n: ${line#TEAM FAIL }"
	done < <(grep "^TEAM FAIL " "$OUT/${names[$i]}.log")
	[[ "${rcs[$i]}" -eq 0 ]] || bad "$n exited ${rcs[$i]}"
done

if grep -qE "^SCRIPT ERROR" "$OUT"/*.log; then
	bad "script errors in the logs"
	grep -hE "^SCRIPT ERROR" "$OUT"/*.log | sort -u | head -5 | sed 's/^/     /'
fi

echo
if [[ $problems -eq 0 ]]; then
	echo "== TEAM CHECK PASS (2v2, ${rtt} ms rtt, ${LOSS}% loss)"
	exit 0
fi
echo "== TEAM CHECK FAIL ($problems problems); logs in $OUT"
exit 1
