#!/usr/bin/env bash
# Runs every check: scripts compile, the Discord check, the M20 tourney check, the M21 road check,
# gdUnit4 unit tests, the
# pause check, the M14 menu check, the M15 room check, the M17 world check, the M11 pageant check,
# the M9 migration check, the M8 armory check,
# the M7 bot check, the
# M6 split check, the M5 team check, the M4 match check, the
# M3 round check, the netfox spike, the M1 ride check and the M2 shot check
# across the latency sweep docs/DESIGN.md calls for, both again through the
# below-ENet proxy, the rewind-window clamp at a latency past the window, and a
# boot smoke test.
#
# Exits non-zero if any fails. Run tools/setup_dev.sh once first.
#
#   tools/run_tests.sh          # everything
#   QUICK=1 tools/run_tests.sh  # skip the latency sweep, keep 80 ms / 5%
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
GODOT="tools/godot.sh"
QUICK="${QUICK:-0}"
failed=()

step() { printf '\n== %s ==\n' "$1"; }

step "Godot: import"
$GODOT --headless --import >/dev/null 2>&1 || failed+=("import")

step "Godot: scripts compile"
# Matched by pattern rather than by position: Godot prints teardown noise after
# the result line, so "the last line" is not the answer.
# Captured, then echoed: `tee /dev/stderr` reopens stderr's path, which truncates the log when the
# whole run is redirected to a file - it wiped this log above every such step until v0.16.0.
compiled="$($GODOT --headless -s res://tools/check_scripts.gd 2>&1 | grep -E "^[0-9]+ scripts, [0-9]+ failed$")"
echo "$compiled"
[[ "$compiled" == *", 0 failed" ]] || failed+=("scripts")

step "Discord check: the native half of Rich Presence loads, binds and tears down"
# v0.13.6. Seconds long, and the only check that touches native code, so it goes
# first: a broken extension build shows here rather than as noise in every run
# after it. It never publishes a status, so it is safe with Discord open.
tools/discord_check.sh 2>&1 | tail -1 | grep -E "discord check: (PASS|FAIL)" \
	|| failed+=("discord check")

step "gdUnit4: pure logic"
# --remote-debug to a closed port stops Godot's interactive debugger looping on
# a script error instead of reporting it.
#
# tests/client holds the logic that is part of the client layer but still pure -
# M4's replay ring, which the killcam reads. It is not in tests/sim because
# nothing in it is authoritative.
#
# It also holds the input edge check (v0.11.2), which is the one suite here that
# presses real keys: Input.parse_input_event moves the state InputDevice reads,
# so a press -> release -> press is exercised rather than mocked. It is here
# because every other check in this file reaches past the input layer and calls
# the simulation directly - which is exactly how a trigger that could never
# report a press shipped for eleven milestones.
$GODOT --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd \
	-a res://tests/sim -a res://tests/client -a res://tests/online --ignoreHeadlessMode -rd res://reports 2>&1 | tail -6 | grep -E "Executed test cases|Exit code"
[[ ${PIPESTATUS[0]} -eq 0 ]] || failed+=("gdUnit4")

step "Pause check: a solo match stops, an online one does not, the hands come off"
# v0.13.1's done-when, and the one check here that makes a claim about an
# addon's internals: netfox recovers from a pause by reading a wall clock, so
# section 1 is what fails loudly the next time netfox is bumped. QUICK skips
# the paired run and keeps the freeze and the input sections, which are the two
# that need one process each.
QUICK="$QUICK" tools/pause_check.sh 2>&1 | tail -6 | grep -E "pause check: (PASS|FAIL)" \
	|| failed+=("pause check")
sleep 3

step "M14 menu check: every page by pad, every ride as promised, settings that stick"
# Printed either way, failed only on PASS's absence: until v0.16.0 the grep took FAIL as a match too.
verdict="$(tools/menu_check.sh 2>&1 | tail -4 | grep -E "menu check: (PASS|FAIL)")"
echo "$verdict"
[[ "$verdict" == *"check: PASS"* ]] || failed+=("menu check")
sleep 3

step "M15 room check: three riders meet on the LAN, ride, read the same results, go again"
# M15's done-when: a lobby room at 80 ms / 5% found by LAN discovery, a late joiner who spectates
# and is then shown the door, and a host who closes the room. Four processes, a few minutes.
verdict="$(tools/room_check.sh 2>&1 | tail -2 | grep -E "room check: (PASS|FAIL)")"
echo "$verdict"
[[ "$verdict" == *"check: PASS"* ]] || failed+=("room check")
sleep 3

step "M16 knight check: profiles migrated and edited by pad, bindings that ride, unlocks, spoils"
# M16's done-when: a version 1 save migrated, profiles made, renamed and struck out by pad; keys and
# pad buttons rebound by pad that drive the rider after a restart; Walnut earned in a match of people
# and refused one kill short; a practice title announced on the Reckoning. A few minutes.
verdict="$(tools/knight_check.sh 2>&1 | tail -4 | grep -E "checks in|knight check: (PASS|FAIL)")"
echo "$verdict"
[[ "$verdict" == *"check: PASS"* ]] || failed+=("knight check")
sleep 3

step "M17 world check: a world rolled around the lists, with no edge on screen"
# v0.17.0. Windowed for two of its four sections - the edge sweep renders every camera in the game
# against a magenta sky - and about five minutes long. Before the ground and forge checks, because
# the world stands on the props they check.
verdict="$(tools/world_check.sh 2>&1 | tail -2 | grep -E "world check: (PASS|FAIL)")"
echo "$verdict"
[[ "$verdict" == *"check: PASS"* ]] || failed+=("world check")

step "M18 weather check: the hour and the weather, and a rider that reads at 500 m in all of it"
# v0.18.0. Windowed for two of its five sections - the 500 m read renders all sixteen hours and
# weathers twice over, and the killcam rides a storm at night to a kill.
verdict="$(tools/weather_check.sh 2>&1 | tail -2 | grep -E "weather check: (PASS|FAIL)")"
echo "$verdict"
[[ "$verdict" == *PASS* ]] || failed+=("weather check")

step "M19 field check: the 128 knights, six tiers, four styles, agreed across a migration"
# v0.19.0. About ten minutes: the ladder and the styles ride eighteen headless matches side by side,
# then three processes and a SIGKILL, a pad walk, and (windowed) the boldest device at 500 m.
verdict="$(tools/field_check.sh 2>&1 | tail -1 | grep -E "field check: (PASS|FAIL)")"
echo "$verdict"
[[ "$verdict" == *PASS* ]] || failed+=("field check")
sleep 3

step "M20 tourney check: a tourney rides to its end in one arena, measured"
# v0.20.0. About twenty minutes: the numbers off tools/tourney_report.tscn, piloted rides to the end,
# a SIGKILL and a RESUME, WITHDRAW and YIELD, a couch pair and a bench, the crowd by mode and on two
# peers, the art and sounds byte for byte, and (windowed) the read at the day's new hours.
verdict="$(tools/tourney_check.sh 2>&1 | tail -1 | grep -E "tourney check: (PASS|FAIL)")"
echo "$verdict"
[[ "$verdict" == *PASS* ]] || failed+=("tourney check")

step "M21 road check: a stretch rides to its town, measured"
# v0.21.0. About an hour: the numbers off tools/road_report.tscn, a piloted stretch carrying a wound,
# a fall back to its town and the end, a SIGKILL and a RESUME, a couch pair's swap, a second player
# taking a knight's seat, and (windowed) the 500 m read in every season, hour and weather.
verdict="$(tools/road_check.sh 2>&1 | tail -1 | grep -E "road check: (PASS|FAIL)")"
echo "$verdict"
[[ "$verdict" == *PASS* ]] || failed+=("road check")

step "M22 purse check: every piece of gear in the sim, the house's edge, a stretch with the purse"
# v0.22.0. About half an hour: the edges over 10,000 plays, one code's purse in two processes, the
# gear and the purse as arithmetic, every piece of gear in the live sim, a piloted stretch with a
# joining knight, a den, a wager and a gate's spoils, the unlocks read back, and two kits.
verdict="$(tools/purse_check.sh 2>&1 | tail -1 | grep -E "purse check: (PASS|FAIL)")"
echo "$verdict"
[[ "$verdict" == *PASS* ]] || failed+=("purse check")

step "M13 ground check: the ground is generated, placed, desaturated and bare"
# M13's done-when, for the half a harness can answer. The other half is a
# picture: tools/ground_shots.sh. It runs before the forge check because what it
# proves first is that nothing downloaded is left in the repository at all.
tools/ground_check.sh 2>&1 | tail -8 | grep -E "ground check: (PASS|FAIL)" \
	|| failed+=("ground check")
sleep 3

step "M12 forge check: the combatants are generated, fit, paint and regenerate"
# M12's done-when, for the half a harness can answer. The other half is a
# picture: tools/forge_shots.sh.
tools/forge_check.sh 2>&1 | tail -8 | grep -E "forge check: (PASS|FAIL)" \
	|| failed+=("forge check")
sleep 3

step "M11 pageant check: the art fits, the sound carries, the herald calls it"
# M11's done-when, for the half a harness can answer. QUICK keeps the fit, the
# champion match and the sound files, and skips the close pass and the crossing.
QUICK="$QUICK" tools/pageant_check.sh 2>&1 | tail -8 | grep -E "pageant check: (PASS|FAIL)" \
	|| failed+=("pageant check")
sleep 3

step "M9 migration check: the host is killed mid-round and the match continues"
# M9's done-when. QUICK keeps the duel, the 2v2 and the control arm and skips
# the splitscreen pair, the chained second migration and the 250 ms repeat.
# Every run SIGKILLs a host, so these processes are meant to die.
QUICK="$QUICK" tools/migration_check.sh 2>&1 | tail -3 | grep -E "MIGRATION CHECK (PASS|FAIL)" \
	|| failed+=("migration check")
sleep 3

step "M8 armory check: camo on the meshes, and a record that persists"
# M8's done-when. QUICK skips the two paired runs, which are the ones that need
# a second process: what is left still paints a full 2v2 and plays a match into
# a save file and back out of it.
QUICK="$QUICK" tools/armory_check.sh 2>&1 | tail -4 | grep -E "armory check: (PASS|FAIL)" \
	|| failed+=("armory check")
sleep 3

step "M7 bot check: the three practice kinds, the tiers, and a bot second"
# M7's done-when. QUICK skips the tier comparison and the duel, which are the
# two long runs: they measure hit rates through the whole shot path, and a hit
# rate needs shots.
QUICK="$QUICK" tools/bot_check.sh 2>&1 | tail -3 | grep -E "bot check: (PASS|FAIL)" \
	|| failed+=("bot check")
sleep 3

step "M6 split check: a splitscreen pair joins an online 2v2"
# M6's done-when. Three processes rather than four, because two of the four
# chairs are two people on one machine: what it measures is whether one peer can
# hold two chairs without the two players becoming one - separate input, shots
# resolved for the chair that fired them, and a round that waits for both.
tools/split_check.sh 2>&1 | tail -3 | grep -E "SPLIT CHECK (PASS|FAIL)" || failed+=("split check")
sleep 3

step "M4 match check: a first-to-3 match played to its end, then a rematch"
# M4's done-when. One latency rather than the sweep, for the reason given below
# for the round check: what this measures is whether a match stops, whether
# both peers stop on the same tick, and whether a rematch lands, none of which
# is a function of the link beyond agreement.
tools/match_check.sh 2>&1 | tail -3 | grep -E "MATCH CHECK (PASS|FAIL)" || failed+=("match check")
sleep 3

step "M5 team check: a 2v2 round played by four processes"
# M5's done-when. Four Godot processes on one machine, so it is the most
# expensive step here and it runs at one latency: what it measures is whether
# four peers agree about a round and whether the handoff lands on the same tick
# everywhere, neither of which is a function of the link beyond agreement.
tools/team_check.sh 2>&1 | tail -3 | grep -E "TEAM CHECK (PASS|FAIL)" || failed+=("team check")
sleep 3

step "M3 round check: a full round played to a kill"
# M3's done-when. One latency rather than the sweep: what this measures is
# whether a round plays and whether both peers agree about it, and that is not a
# function of the link beyond agreement - which the sweep below covers for the
# shot path.
tools/round_check.sh 2>&1 | tail -3 | grep -E "ROUND CHECK (PASS|FAIL)" || failed+=("round check")

step "netfox spike (engine-bump regression check)"
tools/netfox_spike.sh 2>&1 | tail -2 | grep -E "SPIKE (PASS|FAIL)" || failed+=("netfox spike")

# The M1 done-when, and the sweep docs/DESIGN.md asks for in Verification.
# DELAY is one way, so the round trip is twice it.
if [[ "$QUICK" == "1" ]]; then
	sweep=(40)
else
	sweep=(0 20 40 75 125)
fi
for delay in "${sweep[@]}"; do
	step "Ride check: $((delay * 2)) ms rtt, 5% loss"
	PORT=$((48300 + delay * 2)) DELAY="$delay" LOSS=5 TICKS=600 SETTLE=180 TIMEOUT=120 \
		tools/ride_check.sh 2>&1 | grep -E "^FAIL|RIDE CHECK|diverged"
	[[ ${PIPESTATUS[0]} -eq 0 ]] || failed+=("ride check ${delay}ms")
	# Let the machine settle between runs. Each check is two Godot processes
	# measuring how smoothly the other one is being displayed, so starting the
	# next pair while the last is still exiting measures machine load.
	sleep 3
done

# M2's done-when: hit registration honest at each of those latencies. Same
# sweep, because the claim is about the same links.
for delay in "${sweep[@]}"; do
	step "Shot check: $((delay * 2)) ms rtt, 5% loss"
	PORT=$((48800 + delay * 2)) DELAY="$delay" LOSS=5 TICKS=600 TIMEOUT=120 \
		tools/shot_check.sh 2>&1 | grep -E "^FAIL|SHOT CHECK|^   (server|client):"
	[[ ${PIPESTATUS[0]} -eq 0 ]] || failed+=("shot check ${delay}ms")
	sleep 3
done

step "Shot check: 600 ms rtt, where the rewind window must clamp"
# A shooter's view time trails the host by about its one-way delay, so clamping
# needs a one-way delay past the 250 ms window - which nothing in the sweep
# above reaches. An untested bound is not a bound.
CLAMP=1 PORT=48990 DELAY=300 LOSS=5 TICKS=600 TIMEOUT=150 \
	tools/shot_check.sh 2>&1 | grep -E "^FAIL|SHOT CHECK|clamped"
[[ ${PIPESTATUS[0]} -eq 0 ]] || failed+=("shot check clamp")
sleep 3

step "Ride check through the proxy: 80 ms rtt, 5% real loss"
# The proxy sits below ENet, so loss is real and retransmission is real. Slower
# to set up, but it is what to trust when a number has to be exact.
PROXY=1 PORT=48500 PROXY_PORT=48510 DELAY=40 LOSS=5 TICKS=600 SETTLE=180 TIMEOUT=120 \
	tools/ride_check.sh 2>&1 | grep -E "^FAIL|RIDE CHECK|diverged"
[[ ${PIPESTATUS[0]} -eq 0 ]] || failed+=("ride check via proxy")
sleep 3

step "Shot check through the proxy: 80 ms rtt, 5% real loss"
PROXY=1 PORT=48600 PROXY_PORT=48610 DELAY=40 LOSS=5 TICKS=600 TIMEOUT=120 \
	tools/shot_check.sh 2>&1 | grep -E "^FAIL|SHOT CHECK|^   (server|client):"
[[ ${PIPESTATUS[0]} -eq 0 ]] || failed+=("shot check via proxy")

step "Godot: boot"
boot_log="$($GODOT --headless --quit-after 60 2>&1)"
echo "$boot_log" | grep -E "^Quickscope Jousting v" || true
if ! echo "$boot_log" | grep -qE "^Renderer: forward_plus|^Renderer: mobile" \
	|| echo "$boot_log" | grep -qE "SCRIPT ERROR|Parse Error"; then
	echo "$boot_log" | tail -20
	failed+=("boot")
fi

echo
if ((${#failed[@]})); then
	echo "FAILED: ${failed[*]}"
	exit 1
fi
echo "All checks passed."
