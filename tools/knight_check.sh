#!/usr/bin/env bash
# M16's done-when (docs/DESIGN.md, docs/UI_FLOW.md §4.5-§4.6): the Armory rework and rebinding.
#
#   1. profiles  - a version 1 save, migrated on boot (and kept beside the new one as .v1); by pad,
#                  in the Armory, a profile is renamed on the on-screen keyboard, another is made,
#                  given an honorific and made seat 1's, a third is struck out after a confirm;
#                  then a fresh process finds every one of those on disk and on the badge
#   2. bindings  - by pad on the Bindings page: Speed up to the Up arrow and the pad's Y, Ready to
#                  K, Fire to LB (a clash, which swaps); Esc cancels a capture. Then a fresh process:
#                  the Up arrow rides a keyboard player's horse and W does not, the pad's Y rides a
#                  pad player's and RB does not, and the ready prompt names K
#   3. unlocks   - two real players, no bots, each one kill short of Walnut (50 against people):
#                  M8's people match is ridden over an 80 ms / 5% link, and afterwards the Armory
#                  of whoever killed has Walnut earned, new and wearable, and the other's still
#                  says 49/50 and refuses it
#   4. spoils    - a Duel by pad on a save one death short of a practice title: the champion bot
#                  obliges, and the Reckoning announces the title with the airhorn
#
#   tools/knight_check.sh
#   SKIP=unlocks tools/knight_check.sh      # leave out a section (profiles bindings unlocks spoils)
#
# What it cannot answer: whether the showcase looks right. tools/menu_shots.sh photographs it
# whole, in close-up on the rifle, and with a locked camo tried on; look at them.
set -uo pipefail
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; rm -rf "${OUT:-/nonexistent}"; }
trap cleanup EXIT INT TERM
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GODOT="$ROOT/tools/godot.sh"
OUT="$(mktemp -d)"
SKIP="${SKIP:-}"
PORT="${PORT:-47960}"
problems=0
checks=0
fail() { echo "   FAIL: $1"; problems=$((problems + 1)); }
note() { echo "   $1"; }
skipped() { [[ " $SKIP " == *" $1 "* ]]; }

# One driven run of the game. Usage: run <name> <args...>
run() {
	local name="$1"; shift
	timeout "${RUN_TIMEOUT:-300}" "$GODOT" --headless res://tests/menu/knight_check.tscn -- \
		--no-discord --no-steam --mute --attract=off --no-intro "$@" >"$OUT/$name.log" 2>&1
	local rc=$?
	grep -E "^MENU (ok|FAIL)" "$OUT/$name.log" | sed 's/^MENU /   /'
	checks=$((checks + $(grep -cE "^MENU (ok|FAIL)" "$OUT/$name.log")))
	if [[ $rc -ne 0 ]] || ! grep -qE "^MENU [A-Z-]+ PASS" "$OUT/$name.log"; then
		fail "$name (exit $rc)"
		grep -E "SCRIPT ERROR|^ERROR" "$OUT/$name.log" | head -6 | sed 's/^/      /'
	fi
}

quiet_settings() { echo '{"version": 2, "settings": {"intro_sting": false}}' >"$1"; }

# --- 1. profiles -----------------------------------------------------------------------------
if skipped profiles; then
	echo "-- profiles: skipped --"
else
	echo "-- profiles: a version 1 save migrated; made, renamed and struck out by pad --"
	python3 - "$OUT/p.json" <<'PY'
import json, sys
zero = {k: 0 for k in ["kills", "deaths", "headshots", "noscopes", "shields_broken", "horse_hits",
                       "rounds_won", "matches_won", "matches_played"]}
def sheet(**people):
    s = {b: {sp: dict(zero) for sp in ["1v1", "2v2"]} for b in ["people", "practice"]}
    s["people"]["1v1"].update(people)
    return s
json.dump({"version": 1, "profiles": [
    {"name": "Aldric", "loadout": {"horse": "horse_woodland", "rifle": "rifle_gunmetal"}, "stats": sheet(kills=12)},
    {"name": "Brienne", "loadout": {"horse": "horse_hide", "rifle": "bare"}, "stats": sheet(deaths=3)},
]}, open(sys.argv[1], "w"), indent=2)
PY
	cp "$OUT/p.json" "$OUT/p.original.json"
	quiet_settings "$OUT/ps.json"
	run profiles-write --mode=profiles-write "--stats-path=$OUT/p.json" "--settings-path=$OUT/ps.json"
	if cmp -s "$OUT/p.json.v1" "$OUT/p.original.json"; then
		note "ok   the version 1 save is kept beside the new one, byte for byte"
	else
		fail "no copy of the version 1 save at p.json.v1"
	fi
	run profiles-read --mode=profiles-read "--stats-path=$OUT/p.json" "--settings-path=$OUT/ps.json"
	if python3 - "$OUT/p.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
names = [p["name"] for p in d["profiles"]]
seat = next(p for p in d["profiles"] if p["id"] == d["seats"][0])
ok = d["version"] == 5 and names == ["Aldricson", "Cador"] and seat["name"] == "Cador" \
    and seat["honorific"] == "Ser" and d["profiles"][0]["stats"]["people"]["1v1"]["kills"] == 12
print("   ok   the file reads: %s, seat 1 %s %s" % (names, seat["honorific"], seat["name"]) if ok
      else "   FAIL: the file reads %s" % json.dumps(d)[:300])
sys.exit(0 if ok else 1)
PY
	then :; else problems=$((problems + 1)); fi
fi

# --- 2. bindings -----------------------------------------------------------------------------
echo
if skipped bindings; then
	echo "-- bindings: skipped --"
else
	echo "-- bindings: rebound by pad, then riding after a restart --"
	quiet_settings "$OUT/bs.json"
	run bind-write --mode=bind-write "--settings-path=$OUT/bs.json" "--stats-path=$OUT/bp.json"
	run bind-read --mode=bind-read "--settings-path=$OUT/bs.json" "--stats-path=$OUT/bp.json"
fi

# --- 3. unlocks ------------------------------------------------------------------------------
echo
if skipped unlocks; then
	echo "-- unlocks: skipped --"
else
	echo "-- unlocks: a match of people crosses Walnut's 50 kills for whoever kills --"
	for side in host client; do
		python3 - "$OUT/u-$side.json" "$side" <<'PY'
import json, sys
zero = {k: 0 for k in ["kills", "deaths", "headshots", "noscopes", "shields_broken", "horse_hits",
                       "rounds_won", "matches_won", "matches_played"]}
s = {b: {sp: dict(zero) for sp in ["1v1", "2v2"]} for b in ["people", "practice"]}
s["people"]["2v2"]["kills"] = 49
json.dump({"version": 2, "next_id": 3, "seats": ["p1", "p2"], "profiles": [
    {"id": "p1", "name": sys.argv[2].capitalize(), "stats": s},
    {"id": "p2", "name": "Player 2"}]}, open(sys.argv[1], "w"), indent=2)
PY
	done
	SCENE="res://tests/net/armory_check.tscn"
	common=("--port=$PORT" "--timeout=240" "--fps=60" "--seed=20261113" "--delay=40" "--jitter=8"
		"--loss=5" "--mode=people" "--team=1" "--wins=1" "--ticks=5400")
	# Wearing M8's camos, as tools/armory_check.sh does: that harness counts a chair as declared
	# only once it wears something other than the starters, so two starter-clad riders never let
	# its paint check settle (true at v0.15.0 too). The camos cross the wire whether or not they
	# are earned; unlocks are the Armory's business, and the Armory is what is checked after.
	"$GODOT" --headless "$SCENE" -- --server "${common[@]}" "--stats-path=$OUT/u-host.json" \
		--camo=horse_woodland,rifle_walnut >"$OUT/people-host.log" 2>&1 &
	host_pid=$!
	sleep 3
	"$GODOT" --headless "$SCENE" -- --client "${common[@]}" "--stats-path=$OUT/u-client.json" \
		--camo=horse_oxide,rifle_brass >"$OUT/people-client.log" 2>&1 &
	client_pid=$!
	wait "$host_pid"; host_rc=$?
	wait "$client_pid"; client_rc=$?
	for side in host client; do
		rc=$host_rc; [[ $side == client ]] && rc=$client_rc
		result=$(grep -m1 "^ARMORY result=" "$OUT/people-$side.log" | cut -d= -f2-)
		[[ $rc -eq 0 && "$result" == "PASS" ]] || fail "the people match, $side: exit $rc, result ${result:-none}"
	done
	earned=""
	locked=""
	for side in host client; do
		kills=$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); p=d["profiles"][0]["stats"]["people"]; print(p["1v1"]["kills"]+p["2v2"]["kills"])' "$OUT/u-$side.json" 2>/dev/null || echo 0)
		note "$side: $kills kills against people after the match"
		if [[ "$kills" -ge 50 ]]; then earned="$side"; elif [[ "$kills" -eq 49 ]]; then locked="$side"; fi
	done
	if [[ -z "$earned" ]]; then
		fail "nobody crossed 50 kills: the match was not decided by a kill"
	else
		run "unlock-$earned" --mode=unlock-read --expect-walnut=earned "--stats-path=$OUT/u-$earned.json" \
			"--settings-path=$OUT/us.json"
	fi
	if [[ -z "$locked" ]]; then
		note "both peers killed, so there is no locked side to look at this run"
	else
		run "unlock-$locked" --mode=unlock-read --expect-walnut=locked "--stats-path=$OUT/u-$locked.json" \
			"--settings-path=$OUT/us.json"
	fi
fi

# --- 4. spoils -------------------------------------------------------------------------------
echo
if skipped spoils; then
	echo "-- spoils: skipped --"
else
	echo "-- spoils: a Duel earns a practice title, and the Reckoning says so --"
	python3 - "$OUT/s.json" <<'PY'
import json, sys
zero = {k: 0 for k in ["kills", "deaths", "headshots", "noscopes", "shields_broken", "horse_hits",
                       "rounds_won", "matches_won", "matches_played"]}
s = {b: {sp: dict(zero) for sp in ["1v1", "2v2"]} for b in ["people", "practice"]}
s["practice"]["1v1"]["deaths"] = 49
json.dump({"version": 2, "next_id": 3, "seats": ["p1", "p2"], "profiles": [
    {"id": "p1", "name": "Aldric", "honorific": "Sir", "stats": s}, {"id": "p2", "name": "Player 2"}]},
    open(sys.argv[1], "w"), indent=2)
PY
	quiet_settings "$OUT/ss.json"
	RUN_TIMEOUT=360 run spoils --mode=spoils --audio-log "--stats-path=$OUT/s.json" "--settings-path=$OUT/ss.json"
	grep -m1 "^KNIGHT spoils" "$OUT/spoils.log" | sed 's/^/   /'
fi

echo
echo "   $checks checks in the game's own runs"
if [[ $problems -eq 0 ]]; then
	echo "knight check: PASS"
	echo "   What this does not answer: whether the showcase looks right. Run tools/menu_shots.sh and look."
else
	echo "knight check: FAIL ($problems problem(s)); logs kept in $OUT"
	trap - EXIT
	pkill -P $$ >/dev/null 2>&1 || true
fi
exit $((problems == 0 ? 0 : 1))
