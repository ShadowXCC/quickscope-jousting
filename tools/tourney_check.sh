#!/usr/bin/env bash
# M20 tourney check: a tourney rides to its end in one arena, measured.
#
# This is M20's done-when (docs/DESIGN.md, the milestone table):
#
#   1. code     - a code gives the same draw, venue and plan twice, in two processes
#   2. ramp     - the field never gets easier round by round, over 1,000 draws a grade at 32
#   3. odds     - rolled matches land within 3 points of the table over 10,000 rolls, Bo3 and Bo5
#   4. ride     - a 4-entrant storm tourney ridden to its end by a pilot: one ground (one world
#                 computed, the rest eased), every match on its plan, two storms that do not share a
#                 bolt, a save after every match, the final louder than the semi, the record written
#   5. resume   - SIGKILL after the first save; RESUME carries on at the same digest, to the end
#   6. withdraw - WITHDRAW mid-match keeps the draft; RESUME rides that match again from 0-0
#   7. yield    - YIELD gives a placing, and the record keeps it
#   8. couch    - a couch pair drawn together meet in a split duel; a benched player earns nothing
#   9. crowd    - no crowd in a Duel or the Yard; a gallery, a tourney and a final, in that order
#                 of noise; the host and a joiner hear the same crowd
#  10. regen    - the cups, stands, spectators and the crowd's voice regenerate byte for byte
#  11. hours    - windowed: a rider reads at 500 m at every hour the day passes through, in every
#                 weather (tests/world/weather_check.gd --mode=hours). WINDOWED=0 skips it
#
#   tools/tourney_check.sh
#   SKIP="couch hours" tools/tourney_check.sh
set -uo pipefail

cleanup() { pkill -P $$ >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GODOT="$ROOT/tools/godot.sh"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"
PORT="${PORT:-48700}"
SKIP="${SKIP:-}"
problems=0
note() { echo "   $*"; }
bad() { echo "   FAIL: $*"; problems=$((problems + 1)); }
skipped() { [[ " $SKIP " == *" $1 "* ]]; }

report() { timeout 300 "$GODOT" --headless tools/tourney_report.tscn -- "$@" 2>&1; }
code_for() { report "--code=$1" | grep -m1 "^TOURNEY code=" | cut -d= -f2; }
# A headless arena riding a tourney. Usage: ride <name> <limit> <args...>
# Each on a port of its own: a closed session still binds one, on loopback.
ride() {
	local name="$1" limit="$2"; shift 2
	PORT=$((PORT + 1))
	timeout "$limit" "$GODOT" --headless -- --ready --audio-log --world-log --no-discord --no-steam --mute \
		"--port=$PORT" "--stats-path=$OUT/$name.json" "--settings-path=$OUT/settings.json" "$@" \
		>"$OUT/$name.log" 2>&1
}

echo "== tourney check"
echo "   logs in $OUT"

# --- 1. the code ---------------------------------------------------------------------------------
echo
if skipped code; then
	echo "-- code: skipped --"
else
	echo "-- code: one code, one tourney, in any process --"
	CODE32="$(code_for 32,royal,2,8765432,third,bo5)"
	report "--draw=$CODE32" >"$OUT/draw-a.log"
	report "--draw=$CODE32" >"$OUT/draw-b.log"
	a="$(grep -E "^TOURNEY (draw|plan|people)" "$OUT/draw-a.log" | sha256sum | cut -c1-12)"
	b="$(grep -E "^TOURNEY (draw|plan|people)" "$OUT/draw-b.log" | sha256sum | cut -c1-12)"
	keys="$(grep -c "^TOURNEY plan" "$OUT/draw-a.log")"
	note "$CODE32: $(grep -m1 "^TOURNEY draw" "$OUT/draw-a.log" | cut -d' ' -f2-)"
	if [[ -z "$CODE32" || "$keys" -lt 31 ]]; then
		bad "the 32-entrant code did not draw ($keys matches planned)"
	elif [[ "$a" != "$b" ]]; then
		bad "two processes drew $CODE32 differently ($a, $b)"
	else
		note "ok   two processes drew the same field, venue and $keys-match plan ($a)"
	fi
fi

# --- 2. the ramp ---------------------------------------------------------------------------------
echo
if skipped ramp; then
	echo "-- ramp: skipped --"
else
	echo "-- ramp: starting from the bottom, over 1,000 draws a grade --"
	report --ramp=1000 >"$OUT/ramp.log"
	grep -E "^TOURNEY (ramp|FAIL)" "$OUT/ramp.log" | sed 's/^TOURNEY /   /'
	grep -q "^TOURNEY problems=0" "$OUT/ramp.log" || bad "the ramp falls somewhere; see $OUT/ramp.log"
fi

# --- 3. the odds ---------------------------------------------------------------------------------
echo
if skipped odds; then
	echo "-- odds: skipped --"
else
	echo "-- odds: within 3 points over 10,000 rolls --"
	report --odds=10000 >"$OUT/odds.log"
	n="$(grep -c "^TOURNEY odds.* ok$" "$OUT/odds.log")"
	f="$(grep -c "^TOURNEY odds.* FAIL$" "$OUT/odds.log")"
	grep -E "^TOURNEY odds.* FAIL$" "$OUT/odds.log" | sed 's/^TOURNEY /   /'
	[[ "$f" == "0" && "$n" -ge 14 ]] && note "ok   $n pairings, Bo3 and Bo5, all within 3 points" \
		|| bad "$f pairing(s) off the table"
fi

# --- 4. the ride ---------------------------------------------------------------------------------
STORM="$(code_for 4,fair,1,20261115,storm)"
echo
if skipped ride; then
	echo "-- ride: skipped --"
else
	echo "-- ride: a storm tourney of 4, to its end, in one arena ($STORM) --"
	report "--draw=$STORM" >"$OUT/ride-plan.log"
	ride ride 700 "--tourney=$STORM" --tourney-pilot=champion
	python3 - "$OUT/ride.log" "$OUT/ride-plan.log" "$OUT/ride.json" <<'PY' || problems=$((problems + 1))
import json, re, sys
log = open(sys.argv[1]).read().splitlines()
plan = {}
for line in open(sys.argv[2]):
    m = re.match(r"TOURNEY plan key=(\S+) pick=(\{.*\}) storm=(\S+)", line)
    if m:
        plan[m.group(1)] = json.loads(m.group(2))
bad = 0
def say(ok, text):
    global bad
    print("   %s %s" % ("ok  " if ok else "FAIL:", text))
    bad += 0 if ok else 1
rides = [(m.group(1), json.loads(m.group(2))) for m in
         (re.match(r"\[tourney\] riding (\S+) \(.*\) · (\{.*\})$", l) for l in log) if m]
results = [i for i, l in enumerate(log) if l.startswith("[tourney] result ")]
saves = [i for i, l in enumerate(log) if l.startswith("[tourney] saved ")]
over = [l for l in log if l.startswith("[tourney] over")]
say(len(rides) >= 1 and over, "%d match(es) ridden and the tourney over" % len(rides))
grounds = {(p["seed"], p["landscape"], p["terrain"]) for _, p in rides}
say(len(grounds) == 1, "one ground for every match: %s" % sorted(grounds))
m = re.search(r"worlds computed (\d+) · eased (\d+)", over[0] if over else "")
say(m is not None and m.group(1) == "1" and int(m.group(2)) == len(rides) - 1,
    "one world computed, %s eased" % (m.group(2) if m else "?"))
on_plan = all(plan.get(k) == p for k, p in rides)
say(on_plan, "every match rode its plan's weather, hour and sky")
bolts = [l.split("lightning ", 1)[1] for l in log if l.startswith("[weather] lightning ")]
say(len(rides) < 2 or len(set(bolts)) >= 2, "%d storm(s), %d bolt timetable(s)" % (len(bolts), len(set(bolts))))
after = all(any(s > r for s in saves) for r in results) and len(saves) >= len(results) + 1
say(after, "%d result(s), %d save(s): one after every match" % (len(results), len(saves)))
loops = [float(re.search(r"loop ([-0-9.]+)dB", l).group(1)) for l in log if l.startswith("CUE crowd loop")]
say(len(loops) >= 2 and loops[-1] > loops[0], "the final is louder: gallery %s dB" % loops)
rec = json.load(open(sys.argv[3]))["profiles"][0]["stats"].get("tourney", {})
say(rec.get("4/fair", {}).get("entered") == 1 and rec["4/fair"].get("best", 0) > 0,
    "the record: %s" % rec.get("4/fair"))
sys.exit(1 if bad else 0)
PY
	grep -E "SCRIPT ERROR" "$OUT/ride.log" | head -3 | sed 's/^/   /'
fi

# --- 5. resume after a kill -----------------------------------------------------------------------
echo
if skipped resume; then
	echo "-- resume: skipped --"
else
	echo "-- resume: killed after a save, carried on at the same digest --"
	BIG="$(code_for 8,fair,1,77001)"
	PORT=$((PORT + 1))
	timeout 700 "$GODOT" --headless -- --ready --audio-log --no-discord --no-steam --mute "--tourney=$BIG" "--port=$PORT" \
		--tourney-pilot=champion "--stats-path=$OUT/resume.json" "--settings-path=$OUT/settings.json" \
		>"$OUT/resume-1.log" 2>&1 &
	pid=$!
	for _ in $(seq 1 600); do
		grep -q "^\[tourney\] saved .* [1-9][0-9]* result" "$OUT/resume-1.log" && break
		sleep 1
	done
	kill -9 "$pid" 2>/dev/null
	pkill -9 -f "tourney=$BIG" 2>/dev/null
	wait "$pid" 2>/dev/null
	last="$(grep "^\[tourney\] saved " "$OUT/resume-1.log" | tail -1 | awk '{print $3}')"
	# The same save as the killed run: "ride resume" points at resume.json.
	ride resume 700 --tourney-resume --tourney-pilot=champion
	got="$(grep -m1 "^\[tourney\] resumed " "$OUT/resume.log" | awk '{print $3}')"
	note "killed after save $last; resumed at $got"
	if [[ -z "$last" || "$got" != "$last" ]]; then
		bad "the resumed tourney is not the one saved before the kill"
	elif ! grep -q "^\[tourney\] over" "$OUT/resume.log"; then
		bad "the resumed tourney did not ride to its end; see $OUT/resume.log"
	else
		note "ok   it rode on from there to the end"
	fi
fi

# --- 6. withdraw ---------------------------------------------------------------------------------
echo
if skipped withdraw; then
	echo "-- withdraw: skipped --"
else
	echo "-- withdraw: back to the menus, and the match again from 0-0 --"
	W="$(code_for 4,county,1,4141)"
	ride withdraw-1 300 "--tourney=$W" --tourney-pilot=champion --tourney-withdraw=1
	ride withdraw-2 300 --tourney-resume --tourney-pilot=champion "--stats-path=$OUT/withdraw-1.json"
	at="$(grep -m1 "^\[tourney\] withdrawn at " "$OUT/withdraw-1.log" | awk '{print $4}')"
	again="$(grep -m1 "^\[tourney\] resumed " "$OUT/withdraw-2.log" | awk '{print $5}')"
	first="$(grep -m1 "^\[tourney\] riding " "$OUT/withdraw-2.log" | awk '{print $3}')"
	note "withdrew at $at; resumed at $again, riding $first"
	if [[ -z "$at" || "$again" != "$at" || "$first" != "$at" ]]; then
		bad "the withdrawn match is not the one ridden on resume"
	elif ! grep -q "^\[sim\] round 1 on the line" "$OUT/withdraw-2.log"; then
		bad "the resumed match did not start from its first round"
	else
		note "ok   the same match, from round 1 at 0-0"
	fi
fi

# --- 7. yield ------------------------------------------------------------------------------------
echo
if skipped yield; then
	echo "-- yield: skipped --"
else
	echo "-- yield: a placing, kept --"
	Y="$(code_for 8,royal,1,5150)"
	ride yield 300 "--tourney=$Y" --tourney-pilot=champion --tourney-yield=1
	line="$(grep -m1 "finishes: " "$OUT/yield.log")"
	note "${line#\[tourney\] }"
	best="$(python3 -c "import json;print(json.load(open('$OUT/yield.json'))['profiles'][0]['stats']['tourney']['8/royal'].get('best',0))" 2>/dev/null)"
	[[ "$line" == *"Out in the Quarter-final"* && "$best" == "8" ]] \
		&& note "ok   out in the quarter-final, best placing 8 in the record" \
		|| bad "a yield should place 8th of 8 (record best=$best)"
fi

# --- 8. the couch --------------------------------------------------------------------------------
echo
if skipped couch; then
	echo "-- couch: skipped --"
else
	echo "-- couch: a split duel, and a bench that earns nothing --"
	DUEL="$(code_for 4,kings,1,2,couch)"
	ride couch-duel 25 "--tourney=$DUEL" --players=2 --pads=k,0
	if grep -q "^\[tourney\] lineup \[0, 1\] · chairs \[0, 2\]" "$OUT/couch-duel.log" \
			&& grep -q "^\[split\] lineup \[0, 1\]" "$OUT/couch-duel.log"; then
		note "ok   drawn together in round 1: both ride, lanes A and B, splitscreen"
	else
		bad "the couch pair did not meet in a split duel; see $OUT/couch-duel.log"
	fi
	BENCH="$(code_for 4,kings,1,3,couch)"
	# Ridden by Champion bots in the people's own chairs, so each match ends on time: an idle rider
	# against a knight once lasted fifteen passes of 140 m without being shot.
	ride couch-bench 600 "--tourney=$BENCH" --players=2 --pads=k,0 --tourney-autoride=champion
	python3 - "$OUT/couch-bench.log" "$OUT/couch-bench.json" <<'PY' || problems=$((problems + 1))
import json, sys
log = open(sys.argv[1]).read()
d = json.load(open(sys.argv[2]))
by = {p["id"]: p for p in d["profiles"]}
def played(p):
    s = p["stats"]["practice"]
    return s["1v1"]["matches_played"] + s["2v2"]["matches_played"]
lineups = [l for l in log.splitlines() if l.startswith("[tourney] lineup ")]
ok = "[split] lineup [1]" in log and len(lineups) >= 2 and lineups[0].startswith("[tourney] lineup [1]")
print("   %s player 2 rode first alone, full screen; then %s" % ("ok  " if ok else "FAIL:",
      lineups[1] if len(lineups) > 1 else "nothing"))
# By profile, not by seat: a lineup moves the riders between the seats. On a fresh save the first
# player is p1 and the second p2. Each match that ended is credited to the players its lineup
# seated, and to nobody else: a benched player earns nothing.
want = [0, 0]
lineup = []
results = 0
for line in log.splitlines():
    if line.startswith("[tourney] lineup "):
        lineup = json.loads(line.split("lineup ", 1)[1].split(" ·")[0])
    elif line.startswith("[tourney] result "):
        results += 1
        for player in lineup:
            want[player] += 1
counts = [played(by["p1"]), played(by["p2"])]
fair = results >= 2 and counts == want
print("   %s %d match(es) ended; on the record p1 %d, p2 %d, as their lineups seated them (%s)"
      % ("ok  " if fair else "FAIL:", results, counts[0], counts[1], want))
sys.exit(0 if ok and fair else 1)
PY
fi

# --- 9. the crowd --------------------------------------------------------------------------------
echo
if skipped crowd; then
	echo "-- crowd: skipped --"
else
	echo "-- crowd: none in a Duel, louder as it matters, the same on both peers --"
	prev=-999
	for crowd in none gallery tourney final; do
		PORT=$((PORT + 1))
		timeout 20 "$GODOT" --headless -- --solo "--port=$PORT" "--crowd=$crowd" --bot=knight \
			--world-seed=5 --audio-log --mute --no-discord --no-steam >"$OUT/crowd-$crowd.log" 2>&1
		stands="$(grep -m1 "^\[crowd\] stands" "$OUT/crowd-$crowd.log")"
		loop="$(grep -m1 "^CUE crowd loop" "$OUT/crowd-$crowd.log" | grep -oE "[-0-9.]+dB" | tr -d dB)"
		note "$crowd: ${stands#\[crowd\] } · murmur ${loop:-silent}"
		if [[ "$crowd" == "none" ]]; then
			[[ -z "$loop" && "$stands" == *"none"* ]] || bad "a Duel's crowd should be silent and absent"
		else
			if [[ -z "$loop" ]] || ! python3 -c "import sys; sys.exit(0 if $loop > $prev else 1)"; then
				bad "$crowd is not louder than the crowd before it"
			fi
			prev="$loop"
		fi
	done
	# Both peers: the joiner is told the crowd with the rules.
	timeout 25 "$GODOT" --headless -- --host "--port=$((PORT + 2))" --crowd=final --bot=knight --ready \
		--audio-log --mute --no-discord --no-steam --token=host >"$OUT/crowd-host.log" 2>&1 &
	sleep 3
	timeout 20 "$GODOT" --headless -- "--join=127.0.0.1" "--port=$((PORT + 2))" --ready --audio-log \
		--mute --no-discord --no-steam --token=join >"$OUT/crowd-join.log" 2>&1
	wait
	h="$(grep "^\[crowd\] stands" "$OUT/crowd-host.log" | tail -1)"
	j="$(grep "^\[crowd\] stands" "$OUT/crowd-join.log" | tail -1)"
	[[ -n "$h" && "$h" == "$j" ]] && note "ok   host and joiner: ${h#\[crowd\] }" \
		|| bad "the host ($h) and the joiner ($j) see different crowds"
fi

# --- 10. regeneration -----------------------------------------------------------------------------
echo
if skipped regen; then
	echo "-- regen: skipped --"
else
	echo "-- regen: the tourney's art and the crowd's voice, byte for byte --"
	GEN_ART_OUT="$OUT/art" timeout 300 "$GODOT" --headless --script tools/gen_art.gd >"$OUT/gen_art.log" 2>&1
	if diff -rq "$OUT/art/tourney" resources/art/generated/tourney >/dev/null 2>&1; then
		note "ok   $(ls resources/art/generated/tourney | wc -l) tourney meshes regenerate exactly"
	else
		bad "resources/art/generated/tourney is not what tools/gen_art.gd writes"
	fi
	python3 tools/gen_audio.py "--out=$OUT/audio" crowd_cheer crowd_gasp crowd_groan crowd_roar >/dev/null
	same=1
	for id in crowd_cheer crowd_gasp crowd_groan crowd_roar; do
		cmp -s "$OUT/audio/$id.wav" "resources/audio/$id.wav" || { same=0; bad "$id.wav does not regenerate"; }
	done
	[[ $same == 1 ]] && note "ok   the crowd's four sounds regenerate exactly"
fi

# --- 11. the read at the new hours ---------------------------------------------------------------
echo
if skipped hours || [[ "${WINDOWED:-1}" != "1" ]]; then
	echo "-- hours: skipped --"
else
	echo "-- hours: a rider reads at 500 m at every hour the day passes through --"
	timeout 900 "$GODOT" --resolution "${RES:-1280x800}" --position 40,40 res://tests/world/weather_check.tscn \
		-- --mode=hours --no-discord --no-steam >"$OUT/hours.log" 2>&1
	grep -E "^WEATHER (read worst|FAIL)" "$OUT/hours.log" | sed 's/^WEATHER /   /'
	grep -q "^WEATHER done" "$OUT/hours.log" || bad "the read did not finish; see $OUT/hours.log"
	p="$(grep -m1 "^WEATHER problems=" "$OUT/hours.log" | cut -d= -f2)"
	[[ -z "$p" || "$p" == "0" ]] || problems=$((problems + p))
fi

echo
if [[ $problems -eq 0 ]]; then
	echo "tourney check: PASS"
else
	echo "tourney check: FAIL ($problems problem(s)); logs in $OUT"
fi
exit $((problems > 0))
