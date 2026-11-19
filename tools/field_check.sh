#!/usr/bin/env bash
# M19 field check: the field, generated, ridden and remembered.
#
# This is M19's done-when (docs/UI_FLOW.md §7):
#
#   1. roster     - resources/knights/roster.json is what tools/gen_roster.gd writes, byte for
#                   byte, so the 128 are the same on every install
#   2. ladder     - the six tiers as plain bots on bot_check's measuring arm, against a rider that
#                   keeps its line: kills, and kills a shot, never fall down the order; and a page
#                   on the real ladder fires only on the three closest passes
#   3. styles     - four Knight-tier knights, one of each style, on the real ladder: the rusher
#                   rides fastest and shoots closest, the marksman shoots from furthest out, the
#                   ambusher shoots most at a back, the weaver swings widest
#   4. agreement  - three processes print the same knight in the same chair, and the one that
#                   takes the match over when the host is killed still has it
#   5. menus      - a version 2 save migrates to 3 (kept as .v2); by pad, a Duel by tier and style
#                   with no redraw, then by CHOOSE KNIGHT; THE ROLL with one knight met
#   6. banner     - windowed: the boldest device a knight could fly still reads at 500 m, at least
#                   70% as well as a plain banner, in all 16 hours and weathers
#                   (tests/world/weather_check.gd --mode=device). WINDOWED=0 skips it
#
# The styles' numbers are docs/DESIGN.md's M19 done-when: the rusher fastest, at least half the
# marksman's shots past 400 m, at least 40% of the ambusher's at a back once the horses have crossed,
# the weaver widest. Summed over two pattern offsets since v0.20.2, as the ladder always was.
#
# bot_check's plain arms are unchanged by M19: the tier keys still ride plain bots
# (tests/sim/bot_style_test.gd pins every column, and that SQUIRE, KNIGHT and CHAMPION keep their
# enum values), and tools/bot_check.sh is still the check for them. M19 measured them A/B against
# v0.18.5 once (Changes.md).
#
#   tools/field_check.sh               # everything
#   SKIP="ladder styles" tools/field_check.sh
#
# The ladder and the styles run their matches side by side: each is one process with no network
# between peers, so they do not compete for a link, only for cores (16 here). Check the load first.
set -uo pipefail

cleanup() { pkill -P $$ >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GODOT="$ROOT/tools/godot.sh"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"
PORT="${PORT:-48600}"
SEED="${SEED:-20261108}"
MEASURE_TICKS="${MEASURE_TICKS:-5400}"
SKIP="${SKIP:-}"
problems=0
note() { echo "   $*"; }
bad() { echo "   FAIL: $*"; problems=$((problems + 1)); }
skipped() { [[ " $SKIP " == *" $1 "* ]]; }

field() { grep -m1 "^BOT $2=" "$OUT/$1.log" | cut -d= -f2-; }
ride() { field "$1" ride | python3 -c "import json,sys; print(json.load(sys.stdin).get('$2', 0))" 2>/dev/null || echo 0; }

# One bot_check process in the background, hosting practice. Usage: bot <name> <args...>
bot() {
	local name="$1"; shift
	PORT=$((PORT + 1))
	timeout 600 "$GODOT" --headless res://tests/net/bot_check.tscn -- --server "--port=$PORT" \
		--timeout=300 --fps=60 "--seed=$SEED" --mode=solo "$@" >"$OUT/$name.log" 2>&1 &
}

echo "== field check"
echo "   logs in $OUT"

# --- 1. the roster ------------------------------------------------------------------------------
echo
if skipped roster; then
	echo "-- roster: skipped --"
else
	echo "-- roster: the 128 regenerate byte for byte --"
	GEN_ROSTER_OUT="$OUT/roster.json" timeout 120 "$GODOT" --headless --script tools/gen_roster.gd \
		>"$OUT/gen_roster.log" 2>&1 || bad "tools/gen_roster.gd would not run; see $OUT/gen_roster.log"
	if cmp -s "$OUT/roster.json" resources/knights/roster.json; then
		note "ok   resources/knights/roster.json is what the generator writes"
	else
		bad "resources/knights/roster.json is not what tools/gen_roster.gd writes"
	fi
	python3 - resources/knights/roster.json <<'PY' || problems=$((problems + 1))
import collections, json, sys
k = json.load(open(sys.argv[1]))["knights"]
tiers = collections.Counter(x["tier"] for x in k)
cells = collections.Counter((x["tier"], x["style"]) for x in k)
ok = len(k) == 128 and min(tiers.values()) >= 21 and min(cells.values()) >= 4 and len(cells) == 24 \
    and len({x["device"] for x in k}) == 128 and len({x["name"] for x in k}) == 128
print("   %s 128 knights, %s a tier, at least %d of every tier and style, every name and device its own"
      % ("ok  " if ok else "FAIL:", "/".join(str(tiers[t]) for t in
         ["page", "squire", "hedge_knight", "knight", "banneret", "champion"]), min(cells.values())))
sys.exit(0 if ok else 1)
PY
fi

# --- 2. the ladder ------------------------------------------------------------------------------
TIERS="page squire hedge_knight knight banneret champion"
echo
if skipped ladder; then
	echo "-- ladder: skipped --"
else
	echo "-- ladder: six tiers, and harder is never easier --"
	# Against a rider that keeps its line and changes pace, at two offsets of that pace, summed. A
	# bot aims where a rider is, not where it will be, so bot_check's square-wave strafe costs every
	# tier a tick or two of tracking, and the cost lands on whichever tier's cadence meets it: a
	# banneret fired 56 rounds at a full-speed strafe and missed every head by a hair. See
	# --straight in tests/net/bot_check.gd.
	for tier in $TIERS; do
		for off in 0 29; do
			bot "tier-$tier-$off" "--bot=$tier" --passive --unlimited-ammo --straight \
				"--pattern-offset=$off" --separations=240,200,160,140 "--ticks=$MEASURE_TICKS"
		done
	done
	# The page's own limit is the passes it fires on, which needs the real ladder and long enough
	# to reach its third pass.
	bot page-ladder --bot=page --passive --ticks=12000 --timeout=500
	wait
	prev=""
	prev_lethal=0
	prev_kills=0
	for tier in $TIERS; do
		shots=0; kills=0; hits=0
		for off in 0 29; do
			shots=$((shots + $(field "tier-$tier-$off" bot_shots || echo 0)))
			kills=$((kills + $(field "tier-$tier-$off" bot_kills || echo 0)))
			hits=$((hits + $(field "tier-$tier-$off" bot_hits || echo 0)))
			[[ "$(field "tier-$tier-$off" result)" == "PASS" ]] || bad "$tier (offset $off): the run did not pass"
		done
		lethal=$(awk -v k="$kills" -v s="$shots" 'BEGIN { printf "%.3f", (s + 0 > 0) ? k / s : 0 }')
		note "$tier: $shots shots, $hits hits, $kills kills, $lethal kills a shot"
		if [[ -n "$prev" ]]; then
			awk -v a="$prev_lethal" -v b="$lethal" 'BEGIN { exit (b + 0 >= a + 0) ? 0 : 1 }' \
				|| bad "$tier kills less a shot than $prev ($lethal vs $prev_lethal)"
			[[ "$kills" -ge "$prev_kills" ]] || bad "$tier killed fewer than $prev ($kills vs $prev_kills)"
		fi
		prev="$tier"
		prev_lethal="$lethal"
		prev_kills="$kills"
	done
	far=$(ride page-ladder farthest_pass)
	shots=$(ride page-ladder shots)
	note "page on the real ladder: $shots shots, the longest pass it fired on started at ${far} m"
	if [[ "$shots" -gt 0 ]] && awk -v f="$far" 'BEGIN { exit (f + 0 <= 280.5) ? 0 : 1 }'; then
		note "ok   the page fired only on the three closest passes"
	else
		bad "the page fired on a pass of $far m, or not at all ($shots shots)"
	fi
fi

# --- 3. the styles ------------------------------------------------------------------------------
echo
if skipped styles; then
	echo "-- styles: skipped --"
else
	echo "-- styles: four knights of one tier, each riding like itself --"
	declare -A pick
	while read -r style id; do pick[$style]=$id; done < <(python3 -c '
import json
k = json.load(open("resources/knights/roster.json"))["knights"]
for style in ["rusher", "marksman", "ambusher", "weaver"]:
    print(style, next(x["id"] for x in k if x["tier"] == "knight" and x["style"] == style))')
	# [b]Two offsets of the harness rider's pattern, summed (v0.20.2)[/b], as the ladder above sums
	# them. At five rounds a pass one offset put 5 of a marksman's 12 shots past 400 m and the other
	# 22 of 25: a deterministic target measures its own pattern as well as the style.
	OFFSETS="0 29"
	for off in $OFFSETS; do
		bot "style-plain-$off" --bot=knight --passive "--ticks=$MEASURE_TICKS" "--pattern-offset=$off"
		for style in rusher marksman ambusher weaver; do
			bot "style-$style-$off" "--bot=${pick[$style]}" --passive "--ticks=$MEASURE_TICKS" \
				"--pattern-offset=$off"
		done
	done
	wait
	# total <style> <ride field>, mean <style> <ride field>, and the range weighted by shots.
	total() {
		local t=0 off
		for off in $OFFSETS; do t=$(awk -v a="$t" -v b="$(ride "style-$1-$off" "$2")" 'BEGIN { print a + b }'); done
		echo "$t"
	}
	mean() { awk -v t="$(total "$1" "$2")" -v n="$(wc -w <<<"$OFFSETS")" 'BEGIN { printf "%.2f", t / n }'; }
	weighted_range() {
		local num=0 off
		for off in $OFFSETS; do
			num=$(awk -v a="$num" -v r="$(ride "style-$1-$off" shot_range)" -v s="$(ride "style-$1-$off" shots)" \
				'BEGIN { print a + r * s }')
		done
		awk -v n="$num" -v d="$(total "$1" shots)" 'BEGIN { printf "%.1f", (d + 0 > 0) ? n / d : 0 }'
	}
	kills() {
		local t=0 off k
		for off in $OFFSETS; do
			k=$(field "style-$1-$off" bot_kills)
			t=$((t + ${k:-0}))
		done
		echo "$t"
	}
	declare -A speed range back spread shots
	for style in plain rusher marksman ambusher weaver; do
		speed[$style]=$(mean "$style" speed)
		range[$style]=$(weighted_range "$style")
		back[$style]=$(total "$style" back_shots)
		shots[$style]=$(total "$style" shots)
		spread[$style]=$(mean "$style" lateral_sd)
		note "$style${pick[$style]:+ (${pick[$style]})}: ${speed[$style]} m/s, weave sd ${spread[$style]} m, \
${shots[$style]} shots from ${range[$style]} m on average, ${back[$style]} at a back, $(kills "$style") kills"
	done
	most() { # most <array name> <expected winner>: the winner beats every other style
		local -n values="$1"
		local want="$2" s
		for s in rusher marksman ambusher weaver; do
			[[ "$s" == "$want" ]] && continue
			awk -v a="${values[$want]}" -v b="${values[$s]}" 'BEGIN { exit (a + 0 > b + 0) ? 0 : 1 }' || return 1
		done
	}
	most speed rusher && note "ok   the rusher rides fastest" || bad "the rusher is not the fastest"
	awk -v r="${range[rusher]}" -v p="${range[plain]}" 'BEGIN { exit (r + 0 < p + 0) ? 0 : 1 }' \
		&& note "ok   the rusher shoots closer than a plain knight" || bad "the rusher shoots no closer"
	far=$(total marksman past_400)
	most range marksman && awk -v f="$far" -v s="${shots[marksman]}" 'BEGIN { exit (s + 0 > 0 && f * 2 >= s) ? 0 : 1 }' \
		&& note "ok   the marksman shoots from furthest out, $far of ${shots[marksman]} shots past 400 m" \
		|| bad "the marksman does not shoot from furthest out, or under half its shots are past 400 m ($far of ${shots[marksman]})"
	share() { awk -v b="${back[$1]}" -v s="${shots[$1]}" 'BEGIN { printf "%.3f", (s + 0 > 0) ? b / s : 0 }'; }
	declare -A backshare
	for s in rusher marksman ambusher weaver; do backshare[$s]=$(share "$s"); done
	most backshare ambusher && awk -v b="${backshare[ambusher]}" 'BEGIN { exit (b + 0 >= 0.4) ? 0 : 1 }' \
		&& note "ok   the ambusher shoots most at a back (${backshare[ambusher]} of its shots)" \
		|| bad "the ambusher does not shoot at least 40% at a back, or not the most (${backshare[ambusher]})"
	most spread weaver && awk -v w="${spread[weaver]}" -v p="${spread[plain]}" 'BEGIN { exit (w + 0 > p + 0) ? 0 : 1 }' \
		&& note "ok   the weaver swings widest" || bad "the weaver does not swing widest"
	for s in plain rusher marksman ambusher weaver; do
		for off in $OFFSETS; do
			[[ "$(field "style-$s-$off" result)" == "PASS" ]] \
				|| bad "$s (offset $off): the run did not pass (it must land a shot)"
		done
	done
fi

# --- 4. three processes, one field, and a migration ---------------------------------------------
echo
if skipped agreement; then
	echo "-- agreement: skipped --"
else
	echo "-- agreement: three processes, the same knight, kept across a migration --"
	SCENE="res://tests/net/migration_check.tscn"
	RUN_PORT=$((PORT + 50))
	# No timeout wrapper, as in tools/migration_check.sh: the host is killed by its PID, which has
	# to be the engine's (tools/godot.sh ends in exec), and the harness has a deadline of its own.
	mpeer() {
		local name="$1"; shift
		"$GODOT" --headless "$SCENE" -- "--port=$RUN_PORT" --timeout=240 --fps=60 \
			"--seed=$SEED" --ticks=5400 --after=2400 --delay=40 --jitter=8 --loss=5 "$@" \
			>"$OUT/$name.log" 2>&1 &
		PEER_PID=$!
	}
	mpeer agree-host --server --token=host --team=2 --wins=3 --knights=banneret --knights-after=3
	HOST_PID=$PEER_PID
	sleep 3
	mpeer agree-p1 --client --token=p1 "--migrate-port=$((RUN_PORT + 30))" --team=2 --wins=3
	P1_PID=$PEER_PID
	sleep 2
	mpeer agree-p2 --client --token=p2 "--migrate-port=$((RUN_PORT + 31))" --team=2 --wins=3
	P2_PID=$PEER_PID
	deadline=$((SECONDS + 120))
	until grep -q "^ACCOUNT armed=1" "$OUT/agree-host.log" 2>/dev/null || ((SECONDS > deadline)); do sleep 0.5; done
	grep -q "^ACCOUNT armed=1" "$OUT/agree-host.log" || bad "the match never got going"
	sleep 2
	kill -9 "$HOST_PID" 2>/dev/null
	wait "$P1_PID" "$P2_PID" 2>/dev/null
	host=$(grep "^KNIGHTS " "$OUT/agree-host.log" | tail -1 | cut -d' ' -f2-)
	# What each client held when the host died: its last KNIGHTS line before it noticed.
	before() { awk '/host lost/ { exit } /^KNIGHTS / { k = substr($0, 9) } END { print k }' "$OUT/$1.log"; }
	p1=$(before agree-p1)
	p2=$(before agree-p2)
	after1=$(grep "^MIGRATE knights=" "$OUT/agree-p1.log" | cut -d= -f2-)
	after2=$(grep "^MIGRATE knights=" "$OUT/agree-p2.log" | cut -d= -f2-)
	took=$(grep -l "^MIGRATE took_over=1" "$OUT/agree-p1.log" "$OUT/agree-p2.log" 2>/dev/null | xargs -r -n1 basename | sed 's/\.log$//')
	note "host:  ${host:-none}"
	note "p1:    ${p1:-none}, after the handover ${after1:-none}"
	note "p2:    ${p2:-none}, after the handover ${after2:-none}"
	note "took the match over: ${took:-nobody}"
	if [[ -n "$host" && "$host" != "{}" && "$host" == "$p1" && "$host" == "$p2" ]]; then
		note "ok   three processes print the same knight in the same chair"
	else
		bad "the three processes disagree about the knights"
	fi
	if [[ -n "$took" && "$after1" == "$host" && "$after2" == "$host" ]]; then
		note "ok   the successor rides on with the same knight"
	else
		bad "the knights did not survive the migration"
	fi
fi

# --- 5. the menus -------------------------------------------------------------------------------
echo
if skipped menus; then
	echo "-- menus: skipped --"
else
	echo "-- menus: a version 2 save; a Duel by tier and style, by CHOOSE KNIGHT; THE ROLL --"
	echo '{"version": 2, "settings": {"intro_sting": false}}' >"$OUT/fs.json"
	python3 - "$OUT/fp.json" <<'PY'
import json, sys
json.dump({"version": 2, "next_id": 3, "seats": ["p1", "p2"], "profiles": [
    {"id": "p1", "name": "Aldric", "honorific": "Sir", "title": "prestige_squire",
     "loadout": {"horse": "horse_hide", "rifle": "rifle_gunmetal"}},
    {"id": "p2", "name": "Brienne", "loadout": {"horse": "horse_hide", "rifle": "rifle_gunmetal"}}]},
    open(sys.argv[1], "w"))
PY
	cp "$OUT/fp.json" "$OUT/fp.original.json"
	timeout 300 "$GODOT" --headless res://tests/menu/knight_check.tscn -- --no-discord --no-steam --mute \
		--attract=off --no-intro --mode=field "--settings-path=$OUT/fs.json" "--stats-path=$OUT/fp.json" \
		>"$OUT/menus.log" 2>&1
	rc=$?
	grep -E "^MENU (ok|FAIL)" "$OUT/menus.log" | sed 's/^MENU /   /'
	if [[ $rc -ne 0 ]] || ! grep -qE "^MENU [A-Z-]+ PASS" "$OUT/menus.log"; then
		bad "the menu walk (exit $rc)"
		grep -E "SCRIPT ERROR|^ERROR" "$OUT/menus.log" | head -6 | sed 's/^/      /'
	fi
	cmp -s "$OUT/fp.json.v2" "$OUT/fp.original.json" && note "ok   the version 2 file was kept as it was" \
		|| bad "no copy of the version 2 save at fp.json.v2"
fi

# --- 6. the banner at 500 m ---------------------------------------------------------------------
echo
if skipped banner || [[ "${WINDOWED:-1}" != "1" ]]; then
	echo "-- banner: skipped --"
else
	echo "-- banner: the boldest device still reads at 500 m, in all 16 --"
	timeout 900 "$GODOT" --resolution "${RES:-1280x800}" --position 40,40 res://tests/world/weather_check.tscn \
		-- --mode=device --no-discord --no-steam >"$OUT/banner.log" 2>&1
	grep -E "^WEATHER (device|FAIL)" "$OUT/banner.log" | sed 's/^WEATHER /   /'
	grep -q "^WEATHER done" "$OUT/banner.log" || bad "the banner read did not finish; see $OUT/banner.log"
	p="$(grep -m1 "^WEATHER problems=" "$OUT/banner.log" | cut -d= -f2)"
	[[ -z "$p" || "$p" == "0" ]] || problems=$((problems + p))
fi

echo
if [[ $problems -eq 0 ]]; then
	echo "field check: PASS"
else
	echo "field check: FAIL ($problems problem(s)); logs in $OUT"
fi
exit $((problems > 0))
