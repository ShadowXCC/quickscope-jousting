#!/usr/bin/env bash
# M22 purse check: the Long Road's purse (docs/DESIGN.md "The purse" and "Settled at Start M22";
# docs/UI_FLOW.md §7).
#
#   tools/purse_check.sh
#   SKIP="stretch" tools/purse_check.sh    # leave out a section (edge code units sim stretch unlocks kit)
#
# Sections:
#   1. edge     - the house keeps a small edge in every game over 10,000 plays, the coin is fair, and
#                 the dealer will not toss for a last life
#   2. code     - one code, the same shops, events, dens, perks and spoils in two processes
#   3. units    - the gear and the purse as arithmetic (tests/sim/gear_test.gd, purse_test.gd), the
#                 killcam replaying a Remount included
#   4. sim      - every piece of gear in the live sim (tests/net/purse_check.tscn): the chamber, the
#                 bolt, the sway, the snap window, the Destrier, the Buckler, the Great helm, Iron will,
#                 the Breastplate, a Remount on time and a Field dressing at the boundary
#   5. stretch  - a piloted stretch: a knight seeks to join, an inn, a den, a wager joust, the gate and
#                 its perk, the spoils, the town - where a second player takes the knight's seat and
#                 brings a stake
#   6. unlocks  - a fresh process reads what the stretch unlocked, and progression.json is version 5
#   7. kit      - the Marksman sets off with Steady hands, a Pilgrim with a life more
set -uo pipefail
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GODOT="$ROOT/tools/godot.sh"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"
PORT="${PORT:-49100}"
SKIP="${SKIP:-}"
problems=0

note() { echo "   $*"; }
bad() { echo "   FAIL: $*"; problems=$((problems + 1)); }
skipped() { [[ " $SKIP " == *" $1 "* ]]; }
report() { timeout 600 "$GODOT" --headless tools/road_report.tscn -- "$@" 2>&1; }
ride() {
	local name="$1" limit="$2" store="$3"; shift 3
	PORT=$((PORT + 1))
	timeout "$limit" "$GODOT" --headless -- --ready --no-discord --no-steam --mute --road-instant \
		"--port=$PORT" "--stats-path=$OUT/$store.json" "--settings-path=$OUT/settings.json" "$@" \
		>"$OUT/$name.log" 2>&1
}

echo "== purse check"
echo "   logs in $OUT"
# A first stretch with two events and a den on one path, found by the report, and the forks to it.
FOUND="$(report --find=1,drover | grep -m1 "^PURSE find ")"
CODE="$(echo "$FOUND" | sed 's/.*code=\([^ ]*\).*/\1/')"
FORKS="$(echo "$FOUND" | sed 's/.*forks=\([^ ]*\).*/\1/')"

echo
if skipped edge; then
	echo "-- edge: skipped --"
else
	echo "-- edge: the house over 10,000 plays a game --"
	report --edge=10000 >"$OUT/edge.log"
	grep -E "^PURSE (edge|refuse)|^ROAD FAIL" "$OUT/edge.log" | sed 's/^PURSE /   /; s/^ROAD /   /'
	grep -q "^ROAD problems=0" "$OUT/edge.log" || bad "a game's edge is out of bounds; see $OUT/edge.log"
fi

echo
if skipped code; then
	echo "-- code: skipped --"
else
	echo "-- code: one code, one purse, in two processes ($CODE) --"
	report "--purse=$CODE" >"$OUT/purse-a.log"
	report "--purse=$CODE" >"$OUT/purse-b.log"
	a="$(grep "^PURSE " "$OUT/purse-a.log" | sha256sum | cut -c1-12)"
	b="$(grep "^PURSE " "$OUT/purse-b.log" | sha256sum | cut -c1-12)"
	n="$(grep -c "^PURSE " "$OUT/purse-a.log")"
	if [[ -z "$CODE" || "$n" -lt 60 ]]; then
		bad "the code did not roll a purse ($n lines)"
	elif [[ "$a" != "$b" ]]; then
		bad "two processes rolled $CODE's purse differently ($a, $b)"
	else
		note "ok   two processes agree on $n shops, events, dens, perks and spoils ($a)"
		note "     $(grep -c "^PURSE stock" "$OUT/purse-a.log") stocks · $(grep -c "^PURSE event" "$OUT/purse-a.log") events · $(grep -c "^PURSE den" "$OUT/purse-a.log") dens"
	fi
fi

echo
if skipped units; then
	echo "-- units: skipped --"
else
	echo "-- units: the gear and the purse as arithmetic --"
	timeout 600 "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:0 \
		res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/sim/gear_test.gd \
		-a res://tests/sim/purse_test.gd --ignoreHeadlessMode -rd res://reports >"$OUT/units.log" 2>&1
	line="$(sed 's/\x1b\[[0-9;]*m//g' "$OUT/units.log" | grep -m1 "Executed test cases")"
	if sed 's/\x1b\[[0-9;]*m//g' "$OUT/units.log" | grep -q "Exit code: 0"; then
		note "ok   ${line# *}"
	else
		bad "the purse's unit tests failed; see $OUT/units.log"
	fi
fi

echo
if skipped sim; then
	echo "-- sim: skipped --"
else
	echo "-- sim: every piece of gear in the live sim --"
	timeout 600 "$GODOT" --headless tests/net/purse_check.tscn -- --timeout=420 >"$OUT/sim.log" 2>&1
	grep -E "^PURSE (ok|FAIL|chamber|bolt|sway|snap|top|remount|round 2)" "$OUT/sim.log" | sed 's/^PURSE /   /'
	grep -q "^PURSE PASS" "$OUT/sim.log" || bad "the gear did not all measure; see $OUT/sim.log"
fi

echo
if skipped stretch; then
	echo "-- stretch: skipped --"
else
	echo "-- stretch: a pilot rides a stretch with a joining knight, a den and a wager ($CODE, forks $FORKS) --"
	ride stretch 2400 stretch "--road=$CODE" --road-pilot=knight --road-lives=9 --road-stop-towns=1 \
		"--road-option=$FORKS" --road-events=joins,wager --road-choose=joins:take_on,wager:wager_low \
		--road-game=crown_scope --road-take-seat --road-spoils
	python3 - "$OUT/stretch.log" <<'PY' || problems=$((problems + 1))
import re, sys
log = open(sys.argv[1]).read().splitlines()
bad = 0
def say(ok, text):
    global bad
    print("   %s %s" % ("ok  " if ok else "FAIL:", text))
    bad += 0 if ok else 1
def first(pattern):
    for line in log:
        if re.search(pattern, line):
            return line
    return ""
joined = first(r"^\[road\] chose take_on")
say(bool(joined), "a knight sought to join and rode on with the run: %s" % joined.split(" · ")[1] if joined else "nobody joined")
pairs = [l for l in log if re.match(r"^\[road\] joust ", l) and " & " in l]
say(len(pairs) > 0, "%d joust(s) after it ridden as a pair" % len(pairs))
game = first(r"^\[road\] game ")
say(bool(game), "the den dealt: %s" % (game[len("[road] game "):] if game else "nothing"))
bout = first(r"^\[road\] bout over")
say(bool(bout) and bool(first(r"^\[road\] bout 0\.\d+\.\d+#wager")), "an event joust: %s" % (bout.split(" · ")[1] if bout else "none ridden"))
gate_key = re.search(r"^\[road\] joust (0\.\d+\.0) · gate", first(r"^\[road\] joust 0\.\d+\.0 · gate"))
gate = first(r"^\[road\] dressed %s " % re.escape(gate_key.group(1))) if gate_key else ""
perk = re.search(r"gear (\{.*\}) · horses", gate)
say(bool(perk) and perk.group(1) != "{}", "the gate's boss carried a perk: %s" % (perk.group(1) if perk else "none"))
spoils = first(r"^\[road\] spoils: took ")
say(bool(spoils), "the gate's spoils: %s" % (spoils[len("[road] spoils: "):] if spoils else "none taken"))
town = first(r"^\[road\] town ")
say(bool(town), "reached %s" % (town.split(" · ")[0][len("[road] town "):] if town else "no town"))
took = first(r"^\[road\] second seat: couch")
stake = re.search(r"crowns (\d+)/(\d+)", first(r"^\[menu\] road "))
say(bool(took) and bool(stake) and int(stake.group(2)) > 0,
    "a second player took the knight's seat, bringing %s crowns" % (stake.group(2) if stake else "nothing"))
paid = [int(m.group(1)) for m in (re.search(r"^\[road\] paid (\d+)", l) for l in log) if m]
say(len(paid) > 0 and sum(paid) > 0, "%d joust(s) paid %d crowns in all" % (len(paid), sum(paid)))
errors = [l for l in log if "SCRIPT ERROR" in l]
say(not errors, "no script errors (%d)" % len(errors))
sys.exit(1 if bad else 0)
PY
fi

echo
if skipped unlocks || [[ ! -f "$OUT/stretch.json" ]]; then
	echo "-- unlocks: skipped --"
else
	echo "-- unlocks: a fresh process reads what the stretch unlocked --"
	report "--unlocks=$OUT/stretch.json" >"$OUT/unlocks.log"
	grep -E "^PURSE (unlocked|kits|feats)" "$OUT/unlocks.log" | sed 's/^PURSE /   /'
	grep -q "^PURSE kits .*marksman" "$OUT/unlocks.log" || bad "the Marksman kit was not unlocked by reaching a town"
	grep -q "^PURSE unlocked .*great_helm" "$OUT/unlocks.log" || bad "the Great helm was not unlocked by a gate"
	v="$(python3 -c "import json,sys; print(json.load(open(sys.argv[1])).get('version'))" "$OUT/stretch.json")"
	[[ "$v" == "5" ]] && note "ok   progression.json is version $v" || bad "progression.json is version $v, not 5"
fi

echo
if skipped kit; then
	echo "-- kit: skipped --"
else
	echo "-- kit: the Marksman sets off with Steady hands, the Pilgrim with a life more --"
	# Only the setting off and the first joust are read, so each ride is cut short.
	ride kit 90 kit "--road=$CODE" --road-pilot=knight --road-kit=marksman --road-unlock-all
	g="$(grep -m1 "^\[road\] dressed " "$OUT/kit.log")"
	[[ "$g" == *'"0":["steady"]'* ]] && note "ok   the Marksman's first joust rides with ${g#* · gear }" \
		|| bad "the Marksman rode without Steady hands: $g"
	ride pilgrim 40 pilgrim "--road=$CODE" --road-kit=pilgrim --road-unlock-all
	p="$(grep -m1 "· digest " "$OUT/pilgrim.log")"
	[[ "$p" == *"lives 4"* && "$p" == *"kit pilgrim"* ]] && note "ok   the Pilgrim sets off with lives 4" \
		|| bad "the Pilgrim did not set off with four lives: $p"
fi

echo
if [[ "$problems" == "0" ]]; then
	echo "== purse check: PASS"
else
	echo "== purse check: FAIL ($problems)"
fi
exit $((problems > 0))
