#!/usr/bin/env bash
# M7 bot check: practice is a match, and the bots do the playing.
#
# This is M7's done-when. The milestone is "all three practice tiers usable;
# bots fill offline match slots", and this plays each of them and measures what
# they did:
#
#   1. dummies      - fill every empty chair, hold their line, never fire
#   2. mobile       - fill, weave across the lane, never fire
#   3. squire       \
#   4. knight        >  fire through the whole shot path, and land shots
#   5. champion     /
#   6. the tiers    - harder is harder: hit rate and kills rise down the table
#   7. a real duel  - a knight against a harness that shoots back, both ways
#   8. a 2v2 alone  - one player, three bots: a second beside you, a pair opposite
#   9. the range    - standing dummies, hit at 400 m+, scoring nothing
#  10. a 2v2 pair   - two processes, a bot second each, agreeing over a bad link
#
# Runs 3 to 6 are measured with the ammunition economy suspended and a short
# pass ladder: a pass hands out three rounds and three shots is not a hit rate.
# See --unlimited-ammo in tests/net/bot_check.gd. Everything else plays the real
# rules on the real ladder.
#
#   tools/bot_check.sh                     # everything, 80 ms rtt / 5% loss on run 9
#   QUICK=1 tools/bot_check.sh             # skip the tier comparison and the duel
#   DELAY=125 tools/bot_check.sh           # 250 ms rtt on the paired run
#
# DELAY is one way, per end, so the round trip is twice it - matching every
# other check in this directory.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCENE="res://tests/net/bot_check.tscn"
PORT="${PORT:-47977}"
DELAY="${DELAY:-40}"
JITTER="${JITTER:-8}"
LOSS="${LOSS:-5}"
SEED="${SEED:-20261108}"
TICKS="${TICKS:-2700}"
MEASURE_TICKS="${MEASURE_TICKS:-5400}"
TIMEOUT="${TIMEOUT:-300}"
FPS="${FPS:-60}"
QUICK="${QUICK:-0}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"

problems=0
note() { echo "   $*"; }
bad() { echo "FAIL $*"; problems=$((problems + 1)); }

# A field from one run's report.
field() { grep -m1 "^BOT $2=" "$OUT/$1.log" | cut -d= -f2-; }
# The same, as a number, so a run that died before reporting cannot turn an
# arithmetic expansion below into a shell error.
num() { local v; v=$(field "$1" "$2"); [[ "$v" =~ ^-?[0-9]+$ ]] && echo "$v" || echo 0; }

# One process, hosting practice. Usage: solo <name> <args...>
solo() {
	local name="$1"; shift
	PORT=$((PORT + 1))
	"$ROOT/tools/godot.sh" --headless "$SCENE" -- --server "--port=$PORT" \
		"--timeout=$TIMEOUT" "--fps=$FPS" "--seed=$SEED" "$@" \
		>"$OUT/$name.log" 2>&1
	local rc=$?
	local result
	result=$(field "$name" result)
	if [[ "$rc" -ne 0 || "$result" != "PASS" ]]; then
		bad "$name: exit $rc, result ${result:-none}"
		grep -E "^BOT FAIL|SCRIPT ERROR" "$OUT/$name.log" | head -6 | sed 's/^/      /'
	fi
}

echo "== bot check"
echo "   logs in $OUT"

# --- 1 and 2: the kinds that promise not to shoot -----------------------------

echo
echo "== dummies and mobile targets"
for kind in dummy mobile; do
	solo "$kind" "--mode=solo" "--bot=$kind" "--ticks=$TICKS"
	note "$kind: $(field "$kind" bot_seats) chair(s) filled, $(field "$kind" bot_shots) shots fired, \
killed by the harness $(field "$kind" player_kills) time(s)"
	[[ "$(field "$kind" bot_shots)" == "0" ]] || bad "$kind: fired a shot"
	[[ "$(field "$kind" bot_seats)" == "1" ]] || bad "$kind: did not fill the empty chair"
	# A target nobody can kill is not a target. The harness shoots back in these
	# two runs, so this is also the proof that a bot is a real rider in the
	# simulation rather than a decoration.
	if [[ "$(num "$kind" player_kills)" -lt 1 ]]; then
		bad "$kind: the harness never managed to kill it"
	fi
done

# --- 3 to 6: the firing tiers, measured ---------------------------------------

declare -A hits shots kills rate
if [[ "$QUICK" == "1" ]]; then
	echo
	echo "== tiers: skipped (QUICK=1)"
else
	echo
	echo "== the three firing tiers, against a rider that does not shoot back"
	for tier in squire knight champion; do
		solo "$tier" "--mode=solo" "--bot=$tier" "--passive" "--unlimited-ammo" \
			"--separations=240,200,160,140" "--ticks=$MEASURE_TICKS"
		shots[$tier]=$(field "$tier" bot_shots)
		hits[$tier]=$(field "$tier" bot_hits)
		kills[$tier]=$(field "$tier" bot_kills)
		rate[$tier]=$(awk -v h="${hits[$tier]:-0}" -v s="${shots[$tier]:-0}" \
			'BEGIN { printf "%.3f", (s + 0 > 0) ? h / s : 0 }')
		note "$tier: ${shots[$tier]} shots, ${hits[$tier]} hits ($(awk -v r="${rate[$tier]}" \
			'BEGIN { printf "%.0f%%", r * 100 }')), ${kills[$tier]} kills, zones $(field "$tier" zones)"
		note "$tier: window $(field "$tier" window_ms)"
	done

	echo
	echo "== harder is harder"
	for pair in "squire knight" "knight champion"; do
		set -- $pair
		low="$1"; high="$2"
		awk -v a="${rate[$low]}" -v b="${rate[$high]}" 'BEGIN { exit (b + 0 > a + 0) ? 0 : 1 }' \
			&& note "$high lands more than $low (${rate[$high]} vs ${rate[$low]})" \
			|| bad "$high hits no more often than $low (${rate[$high]} vs ${rate[$low]})"
		awk -v a="${kills[$low]:-0}" -v b="${kills[$high]:-0}" 'BEGIN { exit (b + 0 >= a + 0) ? 0 : 1 }' \
			&& note "$high kills at least as often as $low (${kills[$high]} vs ${kills[$low]})" \
			|| bad "$high killed fewer than $low (${kills[$high]} vs ${kills[$low]})"
	done
	# The squire is the tier that is allowed to misjudge the snap window, and the
	# champion is the one that must not. Measured through the shot path rather
	# than read off the table - tests/sim/bot_difficulty_test.gd does the table.
	squire_in=$(field squire window_ms | python3 -c \
		'import json,sys; d=json.load(sys.stdin); print(d.get("in_window",0), d.get("shots",0))' 2>/dev/null)
	champion_in=$(field champion window_ms | python3 -c \
		'import json,sys; d=json.load(sys.stdin); print(d.get("in_window",0), d.get("shots",0))' 2>/dev/null)
	note "in the snap window: squire $squire_in, champion $champion_in"
	set -- $squire_in
	if [[ -n "${2:-}" && "$2" -gt 0 && "$1" -ge "$2" ]]; then
		bad "every one of the squire's $2 shots was inside the window"
	fi
	set -- $champion_in
	if [[ -n "${2:-}" && "$2" -gt 0 && "$1" -lt "$2" ]]; then
		bad "only $1 of the champion's $2 shots were inside the window"
	fi
fi

# --- 7: a duel, both ways -----------------------------------------------------

if [[ "$QUICK" == "1" ]]; then
	echo
	echo "== the duel: skipped (QUICK=1)"
else
	echo
	echo "== a duel against a knight, with the harness shooting back"
	solo duel "--mode=solo" "--bot=knight" "--ticks=$MEASURE_TICKS"
	note "duel: bot $(field duel bot_hits)/$(field duel bot_shots) hits and \
$(field duel bot_kills) kills; the harness took $(field duel player_kills); \
score $(field duel wins_a):$(field duel wins_b)"
	[[ "$(field duel bot_kills)" -ge 1 ]] || bad "duel: the knight never killed the rider"
	[[ "$(field duel player_kills)" -ge 1 ]] || bad "duel: the rider never killed the knight"
fi

# --- 7b: a 2v2 alone, which is what practising a team game looks like ---------

echo
echo "== a 2v2 against bots, alone: a second beside you and the pair opposite"
solo team "--mode=solo" "--team=2" "--bot=knight" "--ticks=$TICKS"
note "team: $(field team bot_seats) bot chairs; the pair opposite fired \
$(field team bot_shots) and hit $(field team bot_hits)"
note "team: your own second's plate was where it meant to be on $(num team screened) of \
$(( $(num team screened) + $(num team unscreened) )) chances, \
$(field team glass_up) ticks ranging, $(field team out_of_arc) out of arc"
[[ "$(field team bot_seats)" == "3" ]] || bad "team: filled $(field team bot_seats) of 3 empty chairs"

# --- 8: the standing dummies --------------------------------------------------

echo
echo "== the range"
solo range "--mode=range" "--bot=dummy" "--range" "--ticks=$TICKS"
note "range: $(field range dummies) dummies standing, $(field range dummy_hits) hits, \
zones $(field range dummy_zones)"
note "range: hit at $(field range dummy_ranges) m"
note "range: $(field range diverged) shots resolved differently from the prediction"
[[ "$(num range dummy_hits)" -ge 1 ]] || bad "range: nothing was hit"
[[ "$(field range diverged)" == "0" ]] || bad "range: the shooter and the host disagreed"
# A dummy is a body with no consequences: hitting one must not move the score.
if [[ "$(field range wins_a)" != "0" || "$(field range wins_b)" != "0" ]]; then
	bad "range: shooting the dummies moved the score"
fi

# --- 9: two processes, a bot second each --------------------------------------

echo
echo "== a 2v2 over a bad link, each player with a bot beside them"
rtt=$(python3 -c "print(2 * $DELAY)")
note "${rtt} ms rtt (${DELAY} ms each way), ${JITTER} ms jitter, ${LOSS}% loss"
PORT=$((PORT + 1))
pair_args=("--mode=pair" "--team=2" "--bot=knight" "--port=$PORT" "--ticks=$TICKS"
	"--timeout=$TIMEOUT" "--fps=$FPS" "--seed=$SEED" "--delay=$DELAY" "--jitter=$JITTER"
	"--loss=$LOSS")

"$ROOT/tools/godot.sh" --headless "$SCENE" -- --server "${pair_args[@]}" \
	>"$OUT/pair-host.log" 2>&1 &
host_pid=$!
# The listen socket needs a moment, and the client has to claim its chair before
# the host fills the rest with bots.
sleep 3
"$ROOT/tools/godot.sh" --headless "$SCENE" -- --client "${pair_args[@]}" \
	>"$OUT/pair-client.log" 2>&1 &
client_pid=$!
wait "$host_pid"; host_rc=$?
wait "$client_pid"; client_rc=$?

for side in pair-host pair-client; do
	result=$(field "$side" result)
	[[ "$result" == "PASS" ]] || {
		bad "$side: result ${result:-none}"
		grep -E "^BOT FAIL|SCRIPT ERROR" "$OUT/$side.log" | head -6 | sed 's/^/      /'
	}
done
[[ "$host_rc" -eq 0 ]] || bad "pair-host: exit $host_rc"
[[ "$client_rc" -eq 0 ]] || bad "pair-client: exit $client_rc"

note "host: $(field pair-host bot_seats) bot chairs; plate where it meant to be on \
$(num pair-host screened) of $(( $(num pair-host screened) + $(num pair-host unscreened) )) \
chances, $(num pair-host glass_up) ticks spent ranging, $(num pair-host out_of_arc) out of arc"
note "client: $(field pair-client compared) ticks compared, \
$(field pair-client disagreements) about the match, \
$(field pair-client bot_disagreements) about the bots"
note "client: the bot's plate moved $(field pair-client plate_seen) from the far end"
note "rtt measured at $(field pair-client rtt_ms) ms"

# --- The verdict --------------------------------------------------------------

echo
if [[ "$problems" -eq 0 ]]; then
	echo "bot check: PASS"
	exit 0
fi
echo "bot check: FAIL ($problems problem(s)); logs in $OUT"
exit 1
