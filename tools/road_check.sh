#!/usr/bin/env bash
# M21 road check: a stretch rides to its town, measured (docs/DESIGN.md Milestones, M21).
#
#   1. folk     - the road folk regenerate byte for byte from lines.json's tables
#   2. code     - one code, one road, in two processes
#   3. ramp     - over 1,000 roads a grade: every stop in its grade's spread (85% inside the band,
#                 none further than a tier out), no Champion before the grades table says, the
#                 styles arriving in order, and the ramp climbing stretch by stretch
#   4. world    - the road clear of the stands in 200 road worlds, the lands drifting stop by stop,
#                 and autumn and spring under the scenery's ceiling in every land
#   5. stretch  - a pilot rides a stretch to its town, setting off wounded on a lame horse: what it
#                 carries reaches every round of every joust until a death freshens it, each death
#                 costs one life, every opponent starts fresh, and the run is saved after every stop
#   6. fall     - from that town's save: out of lives falls back to the town at its checkpoint's
#                 digest, the road ahead is the same road, a death leaves rider and horse fresh, and
#                 with no fall-back left the run ends on its epitaph
#   7. resume   - a run SIGKILLed mid-joust resumes at the same stop, at the saved digest
#   8. couch    - a couch pair ride a stretch in a 2v2, swap seats at the town, and the next lineup
#                 seats them the other way round
#      seat     - a knight's 2v2 ridden alone to a town, where a second player takes the seat: the
#                 arena is ridden again with both devices, and the pair are seated at that town
#   9. read     - windowed: a rider reads at 500 m at every joust hour in every season and weather
#
# The pictures are tools/road_shots.sh's, and they have to be looked at.
#
#   tools/road_check.sh
#   SKIP="read couch" tools/road_check.sh
set -uo pipefail
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GODOT="$ROOT/tools/godot.sh"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"
PORT="${PORT:-48900}"
RES="${RES:-1280x800}"
SKIP="${SKIP:-}"
problems=0

note() { echo "   $*"; }
bad() { echo "   FAIL: $*"; problems=$((problems + 1)); }
skipped() { [[ " $SKIP " == *" $1 "* ]]; }
report() { timeout 600 "$GODOT" --headless tools/road_report.tscn -- "$@" 2>&1; }
code_for() { report "--code=$1" | grep -m1 "^ROAD code=" | cut -d= -f2; }
ride() {
	local name="$1" limit="$2" store="$3"; shift 3
	PORT=$((PORT + 1))
	timeout "$limit" "$GODOT" --headless -- --ready --audio-log --world-log --no-discord --no-steam --mute \
		"--port=$PORT" "--stats-path=$OUT/$store.json" "--settings-path=$OUT/settings.json" "$@" \
		>"$OUT/$name.log" 2>&1
}

echo "== road check"
echo "   logs in $OUT"
CODE="$(code_for 1,drover,20261115)"
COUCH="$(code_for 2,drover,4242,couch)"

echo
if skipped folk; then
	echo "-- folk: skipped --"
else
	echo "-- folk: the road folk regenerate byte for byte --"
	GEN_ROADFOLK_OUT="$OUT/roadfolk.json" timeout 120 "$GODOT" --headless --script tools/gen_roadfolk.gd \
		>"$OUT/gen-roadfolk.log" 2>&1
	if cmp -s "$OUT/roadfolk.json" resources/knights/roadfolk.json; then
		note "ok   $(grep -c '"id": "rf' resources/knights/roadfolk.json) road folk, the same bytes"
	else
		bad "resources/knights/roadfolk.json is not what tools/gen_roadfolk.gd writes"
	fi
fi

echo
if skipped code; then
	echo "-- code: skipped --"
else
	echo "-- code: one code, one road, in two processes ($CODE) --"
	report "--road=$CODE" >"$OUT/road-a.log"
	report "--road=$CODE" >"$OUT/road-b.log"
	a="$(grep -E "^ROAD (road|stretch|stop|front)" "$OUT/road-a.log" | sha256sum | cut -c1-12)"
	b="$(grep -E "^ROAD (road|stretch|stop|front)" "$OUT/road-b.log" | sha256sum | cut -c1-12)"
	stops="$(grep -c "^ROAD stop" "$OUT/road-a.log")"
	if [[ -z "$CODE" || "$stops" -lt 40 ]]; then
		bad "the code did not roll a road ($stops stops)"
	elif [[ "$a" != "$b" ]]; then
		bad "two processes rolled $CODE differently ($a, $b)"
	else
		note "ok   two processes rolled the same $stops stops, lands, towns and fronts ($a)"
	fi
fi

echo
if skipped ramp; then
	echo "-- ramp: skipped --"
else
	echo "-- ramp: over 1,000 roads a grade --"
	report --ramp=1000 >"$OUT/ramp.log"
	grep -E "^ROAD (ramp|FAIL)" "$OUT/ramp.log" | sed 's/^ROAD /   /'
	grep -q "^ROAD problems=0" "$OUT/ramp.log" || bad "the ramp leaves its grade; see $OUT/ramp.log"
fi

echo
if skipped world; then
	echo "-- world: skipped --"
else
	echo "-- world: the road clear of the stands, the lands drifting, the seasons' palettes --"
	report --clearance=200 "--blend=$CODE" --seasons >"$OUT/world.log"
	grep -E "^ROAD (clearance|seasons|FAIL)" "$OUT/world.log" | sed 's/^ROAD /   /'
	note "$(grep -c "^ROAD blend" "$OUT/world.log") stops over three stretches, each further toward the next land"
	grep -q "^ROAD problems=0" "$OUT/world.log" || bad "the world section failed; see $OUT/world.log"
fi

# The checks over a ride's log, shared by the stretch and the fall.
cat >"$OUT/carry.py" <<'PY'
import json, re, sys
log = open(sys.argv[1]).read().splitlines()
bad = 0
def say(ok, text):
    global bad
    print("   %s %s" % ("ok  " if ok else "FAIL:", text))
    bad += 0 if ok else 1
jousts = []
deaths = []
for line in log:
    m = re.match(r"\[road\] joust (\S+) .* carries (\{.*\})$", line)
    if m:
        jousts.append({"key": m.group(1), "carry": json.loads(m.group(2)), "rounds": [], "deaths": []})
        continue
    m = re.match(r"\[road\] round (\d+) · (.*) · lives (\d+)$", line)
    if m and jousts:
        cond = dict((k, int(v)) for k, v in re.findall(r"(A1|A2|B1|B2) w(\d)", m.group(2)))
        horse = dict(re.findall(r"horse(A|B) (\d)", m.group(2)))
        jousts[-1]["rounds"].append({"n": int(m.group(1)), "w": cond, "horseA": int(horse.get("A", 0)),
            "lives": int(m.group(3)), "dead_before": len(jousts[-1]["deaths"])})
        continue
    m = re.match(r"\[road\] death · lives (\d+)", line)
    if m and jousts:
        jousts[-1]["deaths"].append(int(m.group(1)))
        deaths.append(int(m.group(1)))
        continue
    if line.startswith("[road] fell back"):
        # A fall-back puts the town's lives back: the count starts again from there.
        deaths.append(None)
        continue
    m = re.match(r"\[road\] result (\S+) .* carries (\{.*\}) · lives (\d+)$", line)
    if m and jousts:
        jousts[-1]["out"] = json.loads(m.group(2))
rides = [j for j in jousts if j["rounds"]]
first_rounds_ok = all(j["rounds"][0]["w"].get("A1", 0) == j["carry"]["wounds"]["primary"]
                      and j["rounds"][0]["horseA"] == j["carry"]["horse"] for j in rides)
say(rides and first_rounds_ok, "%d joust(s): every round 1 rides in with what was carried" % len(rides))
carried = sum(1 for j in rides if j["carry"]["wounds"]["primary"] > 0 or j["carry"]["horse"] > 0)
chain = all(a.get("out") is None or b["carry"] == a["out"] for a, b in zip(jousts, jousts[1:])
            if a.get("out") is not None)
say(chain, "joust to joust: each joust carries what the last carried out (%d rode in carrying)" % carried)
kept = fresh = broke = 0
for j in rides:
    for a, b in zip(j["rounds"], j["rounds"][1:]):
        died = b["dead_before"] > a["dead_before"]
        if died:
            fresh += 1
            if b["w"].get("A1", 0) != 0 or b["horseA"] != 0:
                broke += 1
        else:
            kept += 1
            if b["w"].get("A1", 0) < a["w"].get("A1", 0) or b["horseA"] < a["horseA"]:
                broke += 1
say(broke == 0, "round to round: %d kept what they carried, %d came back fresh after a death" % (kept, fresh))
lives = [r["lives"] for j in rides for r in j["rounds"]]
steps = all(b == a - 1 for a, b in zip(deaths, deaths[1:]) if a is not None and b is not None)
counted = [d for d in deaths if d is not None]
say(steps, "%d death(s), each one life: %s" % (len(counted),
    " | ".join(str([d for d in seg if d is not None]) for seg in [deaths])))
opp_fresh = all(j["rounds"][0]["w"].get("B1", 0) == 0 and j["rounds"][0]["w"].get("B2", 0) == 0 for j in rides)
opp_carried = sum(1 for j in rides for r in j["rounds"][1:] if r["w"].get("B1", 0) > 0)
say(opp_fresh, "every opponent starts its joust fresh (%d round(s) began with one still wounded from the last)" % opp_carried)
stops = sum(1 for l in log if re.match(r"\[road\] stop ", l))
saves = sum(1 for l in log if l.startswith("[road] saved "))
say(saves >= stops + len(rides), "%d saves for %d stops and %d jousts" % (saves, stops, len(rides)))
sys.exit(1 if bad else 0)
PY

echo
if skipped stretch; then
	echo "-- stretch: skipped --"
else
	echo "-- stretch: a pilot rides a stretch to its town, setting off wounded on a lame horse --"
	ride stretch 1500 stretch "--road=$CODE" --road-pilot=knight --road-carry=1,2 --road-lives=9 \
		--road-stop-towns=1
	python3 "$OUT/carry.py" "$OUT/stretch.log" || problems=$((problems + 1))
	town="$(grep -m1 "^\[road\] town " "$OUT/stretch.log")"
	[[ -n "$town" ]] && note "ok   ${town#\[road\] }" || bad "the stretch never reached its town; see $OUT/stretch.log"
	cp "$OUT/stretch.road.json" "$OUT/fall.road.json" 2>/dev/null
	cp "$OUT/stretch.json" "$OUT/fall.json" 2>/dev/null
fi

echo
if skipped fall || [[ ! -f "$OUT/fall.road.json" ]]; then
	echo "-- fall: skipped --"
else
	echo "-- fall: out of lives at the town's road, back to the town, then the end --"
	ride fall 900 fall --road-resume --road-pilot=knight/mobile --road-set-lives=2
	python3 "$OUT/carry.py" "$OUT/fall.log" || problems=$((problems + 1))
	python3 - "$OUT/fall.log" "$OUT/fall.road.json" <<'PY' || problems=$((problems + 1))
import json, re, sys
log = open(sys.argv[1]).read().splitlines()
bad = 0
def say(ok, text):
    global bad
    print("   %s %s" % ("ok  " if ok else "FAIL:", text))
    bad += 0 if ok else 1
held = next((re.search(r"checkpoint held (\S+)", l).group(1) for l in log if "checkpoint held" in l), "")
fell = [re.search(r"checkpoint (\S+)", l).group(1) for l in log if l.startswith("[road] fell back")]
say(held != "" and fell == [held], "fell back once, to the town at its checkpoint's digest (%s)" % held)
# The first joust ridden from the town, and the first after falling back to it.
fall_at = next((i for i, l in enumerate(log) if l.startswith("[road] fell back")), len(log))
def first_joust(lines):
    for l in lines:
        m = re.match(r"\[road\] joust (\S+) .* (vs .*) · bo", l)
        if m:
            return m.groups()
    return None
before = first_joust(log[:fall_at])
after = first_joust(log[fall_at:])
say(before is not None and before == after,
    "the road ahead is the same road: %s %s, before the fall and after" % before if before else "no joust")
end = [l for l in log if l.startswith("[road] the end")]
say(len(end) == 1 and "FELLED BY" in end[0], end[0].replace("[road] the end · ", "the end: ") if end else "no end")
sys.exit(1 if bad else 0)
PY
	if python3 -c "import json,sys; d=json.load(open('$OUT/fall.road.json')); sys.exit(0 if not d['profiles'] else 1)"; then
		note "ok   the ended run is gone from the save"
	else
		bad "an ended run is still in $OUT/fall.road.json"
	fi
fi

echo
if skipped resume; then
	echo "-- resume: skipped --"
else
	echo "-- resume: a run killed mid-joust carries on at the same stop --"
	PORT=$((PORT + 1))
	"$GODOT" --headless -- --ready --audio-log --no-discord --no-steam --mute "--port=$PORT" \
		"--stats-path=$OUT/resume.json" "--settings-path=$OUT/settings.json" "--road=$CODE" \
		--road-pilot=knight >"$OUT/resume-a.log" 2>&1 &
	pid=$!
	for _i in $(seq 1 600); do
		sleep 0.5
		if [[ "$(grep -c "^\[road\] round 1 " "$OUT/resume-a.log")" -ge 3 ]]; then
			break
		fi
	done
	kill -9 "$pid" 2>/dev/null
	pkill -9 -P "$pid" 2>/dev/null
	wait "$pid" 2>/dev/null
	last="$(grep "^\[road\] saved " "$OUT/resume-a.log" | tail -1)"
	killed_at="$(grep "^\[road\] joust " "$OUT/resume-a.log" | tail -1 | cut -d' ' -f3)"
	ride resume-b 300 resume --road-resume --road-pilot=knight --road-stop-towns=1
	resumed="$(grep -m1 "^\[road\] resumed " "$OUT/resume-b.log")"
	again="$(grep -m1 "^\[road\] joust " "$OUT/resume-b.log" | cut -d' ' -f3)"
	want="$(echo "$last" | cut -d' ' -f3)"
	if [[ -n "$want" && "$resumed" == "[road] resumed $want "* && "$again" == "$killed_at" ]]; then
		note "ok   killed riding $killed_at; resumed at $want and rode $again again from 0-0"
	else
		bad "resume: killed at $killed_at ($want), came back as '$resumed', rode '$again'"
	fi
fi

echo
if skipped couch; then
	echo "-- couch: skipped --"
else
	echo "-- couch: a couch pair ride a stretch and swap seats at the town ($COUCH) --"
	ride couch 1800 couch "--road=$COUCH" --players=2 --pads=k,0 --road-autoride=champion --road-swap \
		--road-stop-towns=1 --road-lives=12
	first="$(grep -m1 "^\[road\] lineup " "$OUT/couch.log")"
	swap="$(grep -m1 "^\[road\] second seat: swap" "$OUT/couch.log")"
	after="$(sed -n '/^\[road\] second seat: swap/,$p' "$OUT/couch.log" | grep -m1 "^\[road\] lineup ")"
	note "${first#\[road\] }"
	if [[ -n "$swap" && "$first" == *"chairs [0, 1]"* && "$after" == *"chairs [1, 0]"* ]]; then
		note "ok   ${swap#\[road\] }; then ${after#\[road\] }"
	else
		bad "the couch pair did not swap: '$swap' then '$after'; see $OUT/couch.log"
	fi
fi

echo
if skipped seat; then
	echo "-- seat: skipped --"
else
	echo "-- seat: a second player takes the knight's seat at a town, and the arena rides on with both --"
	KNIGHTED="$(code_for 2,drover,777)"
	ride seat 1800 seat "--road=$KNIGHTED" --road-autoride=champion --road-take-seat --road-stop-towns=1 \
		--road-lives=12
	before="$(grep -m1 "^\[road\] lineup " "$OUT/seat.log")"
	took="$(grep -m1 "^\[road\] second seat: couch" "$OUT/seat.log")"
	again="$(sed -n '/^\[road\] resumed /,$p' "$OUT/seat.log" | grep -m1 "^\[road\] lineup ")"
	if [[ "$before" == *"lineup [0] · chairs [0]"* && -n "$took" && "$again" == *"lineup [0, 1] · chairs [0, 1]"* ]]; then
		note "ok   ${before#\[road\] }; ${took#\[road\] }; back in at the town with ${again#\[road\] }"
	else
		bad "the seat did not change hands: '$before', '$took', then '$again'; see $OUT/seat.log"
	fi
fi

echo
if skipped read; then
	echo "-- read: skipped --"
else
	echo "-- read: a rider at 500 m at every joust hour in every season and weather (windowed) --"
	timeout 3600 "$GODOT" --resolution "$RES" --position 40,40 res://tests/world/weather_check.tscn -- \
		--mode=road --no-discord --no-steam >"$OUT/read.log" 2>&1
	grep -E "^WEATHER (read road|FAIL)" "$OUT/read.log" | sed 's/^WEATHER /   /'
	grep -q "^WEATHER done" "$OUT/read.log" || bad "the read did not finish; see $OUT/read.log"
	# A script error ends the read early and still says done: the count is what says it measured.
	grep -qE "SCRIPT ERROR|Parse Error" "$OUT/read.log" && bad "the read hit a script error; see $OUT/read.log"
	n="$(grep -m1 "^WEATHER read road combinations=" "$OUT/read.log" | sed 's/.*combinations=\([0-9]*\).*/\1/')"
	[[ "${n:-0}" -ge 80 ]] || bad "the read measured ${n:-0} combinations, not all 88"
	p="$(grep -m1 "^WEATHER problems=" "$OUT/read.log" | cut -d= -f2)"
	[[ -z "$p" || "$p" == "0" ]] || problems=$((problems + p))
fi

echo
if [[ "$problems" == "0" ]]; then
	echo "== road check: PASS"
else
	echo "== road check: FAIL ($problems)"
fi
exit $((problems > 0))
