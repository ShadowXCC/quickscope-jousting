#!/usr/bin/env bash
# M6 split check: a splitscreen pair joins an online 2v2 and fills one team.
#
# This is M6's done-when. tools/team_check.sh plays a 2v2 as four processes, one
# to a chair; this one plays it as THREE, because two of the four chairs are two
# people on one sofa. What it asks is what only exists then:
#
#   - do all three peers agree that lane B's two chairs belong to ONE peer
#   - do the pair's two chairs carry genuinely different input
#   - is each shot resolved for the chair that actually fired it
#   - does the round wait for both of the pair to say they are ready
#   - and do three peers still agree about the round itself
#
#   tools/split_check.sh                      # 80 ms rtt, 5% loss
#   DELAY=0 LOSS=0 tools/split_check.sh       # clean loopback, for comparison
#   DELAY=125 tools/split_check.sh            # 250 ms rtt, the top of the sweep
#   TICKS=2400 tools/split_check.sh           # a shorter run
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
SCENE="res://tests/net/split_check.tscn"
PORT="${PORT:-47975}"
DELAY="${DELAY:-40}"
JITTER="${JITTER:-8}"
LOSS="${LOSS:-5}"
SEED="${SEED:-20261108}"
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

# Three processes, four chairs. The host and one client take lane A a chair
# each; the third process is two people on one sofa and takes the whole of lane
# B. The pair JOINS rather than hosts, which is the case the milestone is about:
# a pair hosting proves the two windows, a pair at the far end of a link proves
# the ownership.
names=(host client pair)
seats=("0" "1" "2,3")

rtt=$(python3 -c "print(2 * $DELAY)")
echo "== split check: ${rtt} ms rtt (${DELAY} ms each way), ${JITTER} ms jitter, ${LOSS}% loss"
echo "   2v2, three processes; lane B is one machine with two players"
echo "   $TICKS ticks at $FPS fps; logs in $OUT"

pids=()
"$ROOT/tools/godot.sh" --headless "$SCENE" -- --server "--seats=${seats[0]}" "${common[@]}" \
	>"$OUT/${names[0]}.log" 2>&1 &
pids+=($!)

# The listen socket needs a moment, and the clients are staggered: each asks for
# its chair before the next one arrives, so the roster settles without anybody
# having to ask twice.
sleep 3
for i in 1 2; do
	"$ROOT/tools/godot.sh" --headless "$SCENE" -- --client "--seats=${seats[$i]}" "${common[@]}" \
		>"$OUT/${names[$i]}.log" 2>&1 &
	pids+=($!)
	sleep 2
done

rcs=()
for pid in "${pids[@]}"; do
	wait "$pid"
	rcs+=($?)
done

field() { grep -m1 "^SPLIT $2=" "$OUT/$1.log" | cut -d= -f2-; }

for i in 0 1 2; do
	echo
	echo "-- ${names[$i]} --"
	grep -E "^\[split|^SPLIT|SCRIPT ERROR" "$OUT/${names[$i]}.log" | head -22
done

problems=0
note() { echo "   $*"; }
bad() { echo "FAIL $*"; problems=$((problems + 1)); }

echo
echo "== three accounts of one 2v2"
for i in 0 1 2; do
	n="${names[$i]}"
	filled=$(field "$n" filled)
	if [[ -z "$filled" || "$filled" == "-1" ]]; then
		bad "$n: the arena never filled"
		continue
	fi
	note "$n: chairs $(field "$n" chairs), filled at tick $filled, $(field "$n" samples) samples"
	note "$n: outcomes $(field "$n" outcomes)  ·  score $(field "$n" wins_a):$(field "$n" wins_b)"
done

echo
echo "== one peer, two chairs"
pair_peer=""
for i in 0 1 2; do
	n="${names[$i]}"
	faults=$(field "$n" ownership_faults)
	chairs=$(field "$n" pair_chairs)
	peer=$(field "$n" pair_peer)
	[[ "$faults" == "0" ]] || bad "$n: $faults sample ticks where lane B was not one peer's"
	[[ "$chairs" == "2" ]] || bad "$n: saw the pair holding $chairs chair(s), expected 2"
	if [[ -z "$pair_peer" ]]; then
		pair_peer="$peer"
	elif [[ "$peer" != "$pair_peer" ]]; then
		bad "$n: thinks the pair is peer $peer; another peer says $pair_peer"
	fi
	note "$n: lane B is peer $peer, holding $chairs chairs, $faults faults"
done

echo
echo "== two players, not one played twice"
for i in 0 1 2; do
	n="${names[$i]}"
	spread=$(field "$n" aim_spread)
	note "$n: the pair's chairs aimed up to ${spread} degrees apart"
	awk -v s="$spread" 'BEGIN { exit (s + 0 >= 5.0) ? 0 : 1 }' \
		|| bad "$n: the pair's two chairs never aimed apart - one input in two chairs?"
done

echo
echo "== every shot to the chair that fired it"
for i in 0 1 2; do
	n="${names[$i]}"
	wrong=$(field "$n" misattributed)
	seen=$(field "$n" attributed)
	asked=$(field "$n" asked)
	[[ "$wrong" == "0" ]] || bad "$n: $wrong shot(s) resolved for a chair that did not fire them"
	# A peer riding only a second never pulls a trigger: the rifle is its
	# primary's. Nothing to attribute there is the role working, not a fault.
	[[ "$asked" == "0" || "$seen" != "0" ]] \
		|| bad "$n: pulled $asked trigger(s) and matched none to a chair"
	note "$n: $asked trigger(s) pulled, $seen matched to the chair that fired, $wrong misattributed"
done

echo
echo "== the round waited for everybody"
for i in 0 1 2; do
	n="${names[$i]}"
	early=$(field "$n" formed_early)
	ready=$(field "$n" ready_chairs)
	[[ "$early" == "0" ]] || bad "$n: a round formed with a chair that had not readied"
	[[ "$ready" == "4" ]] || bad "$n: only $ready of 4 chairs ever declared ready"
	note "$n: $ready chairs readied, first round formed at tick $(field "$n" formed)"
done

echo
echo "== did all three peers play the same round"
for i in 1 2; do
	n="${names[$i]}"
	d=$(field "$n" disagreed)
	t=$(field "$n" death_disagreed)
	[[ "$d" == "0" ]] || bad "$n: $d sample ticks disagreed with the host"
	[[ "$d" == "0" ]] && note \
		"$n: agreed at every sample tick ($(field "$n" side_lagging) side in flight, $(field "$n" score_lagging) score in flight)"
done

echo
echo "== hit registration"
for i in 0 1 2; do
	n="${names[$i]}"
	dv=$(field "$n" diverged)
	cr=$(field "$n" claims_refused)
	[[ "$dv" == "0" ]] || bad "$n: $dv unexplained divergences"
	[[ "$cr" == "0" ]] || bad "$n: the host refused $cr accounts of a shooter's own state"
	[[ "$dv" == "0" && "$cr" == "0" ]] && note "$n: no unexplained divergences"
done

echo
echo "== in-engine checks"
for i in 0 1 2; do
	n="${names[$i]}"
	while IFS= read -r line; do
		bad "$n: ${line#SPLIT FAIL }"
	done < <(grep "^SPLIT FAIL " "$OUT/${names[$i]}.log")
	[[ "${rcs[$i]}" -eq 0 ]] || bad "$n exited ${rcs[$i]}"
done

if grep -qE "^SCRIPT ERROR" "$OUT"/*.log; then
	bad "script errors in the logs"
	grep -hE "^SCRIPT ERROR" "$OUT"/*.log | sort -u | head -5 | sed 's/^/     /'
fi

echo
if [[ $problems -eq 0 ]]; then
	echo "== SPLIT CHECK PASS (a local pair filled one team, ${rtt} ms rtt, ${LOSS}% loss)"
	exit 0
fi
echo "== SPLIT CHECK FAIL ($problems problems); logs in $OUT"
exit 1
