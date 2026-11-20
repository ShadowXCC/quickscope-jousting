#!/usr/bin/env bash
# Frame time and GPU budget, at one viewport and at two.
#
# docs/DESIGN.md schedules Deck-class profiling at M4, M6 and M11, and sets the
# target: 1v1 at 60 fps at 1280x800 on a Deck, and 2P splitscreen at 60 fps with
# resolution scaling. M4 skipped it. This is the harness that answers it.
#
# What it measures is built into the shipped binary (--profile), not into this
# script - a Deck has no checkout, no pinned engine and no shell harness, and
# the export filter leaves tools/ out. So this runs the same measurement a Deck
# runs, on whatever machine it is called from, and prints the two side by side.
#
#   tools/perf_check.sh                  # 1280x800, one view then two
#   SECONDS_EACH=30 tools/perf_check.sh  # longer samples
#   RES=1920x1080 tools/perf_check.sh    # a desktop screen
#   SCALE=0.8 tools/perf_check.sh        # with resolution scaling
#   AB=0 tools/perf_check.sh             # skip the greybox and no-viewmodel comparisons
#
# From M11 each configuration is run twice: once with the models and once with
# --greybox, which draws the primitives the game had before the art pass. "The
# art costs 2 ms" is a claim about a difference, and a difference needs two runs
# of the same build on the same machine in the same minute - not a number from
# a milestone ago taken on whatever the GPU was doing that day.
#
# ON A DECK, run tools/deck_check.sh (v0.18.1): it exports, copies the build over SSH, rides
# every arm below and more in Game Mode, and pulls the numbers back. By hand, from an exported
# build, the commands are these. The bare -- is required and is not a typo: an exported binary
# hands the engine everything before it, so without the separator these flags never reach the
# game and it boots to the menu and sits there.
#
#   ./QuickscopeJousting.x86_64 -- --profile=20 --team=1
#   ./QuickscopeJousting.x86_64 -- --profile=20 --team=1 --greybox
#   ./QuickscopeJousting.x86_64 -- --profile=20 --team=2 --players=2
#   ./QuickscopeJousting.x86_64 -- --profile=20 --team=2 --players=2 --greybox
#   ./QuickscopeJousting.x86_64 -- --profile-menu=20
#   ./QuickscopeJousting.x86_64 -- --profile-menu=20 --greybox
#   ./QuickscopeJousting.x86_64 -- --profile=20 --team=1 --weather=storm --time=night
#   ./QuickscopeJousting.x86_64 -- --profile=20 --team=2 --players=2 --weather=storm --time=night
#   ./QuickscopeJousting.x86_64 -- --profile=20 --team=1 --weather=storm --time=night --crowd=final
#   ./QuickscopeJousting.x86_64 -- --profile=20 --team=2 --players=2 --weather=storm --time=night --crowd=final
#
# From M21 one more rides the Long Road at its capital (--road-at=6.last): the walled city in view,
# the road drawn, a full stand and the King's Champion, with a pilot in the person's chair.
#
# From M20 two more ride a tourney final's crowd (--crowd=final): every stand full and on its feet,
# in a storm at night - the most this game draws at once, which is what a tourney final under the
# torches can be. The other arms keep the gallery the command line always had.
#
# From M18 the arms ride in a clear noon (--weather=clear --time=noon), so a number is the same
# world's from one run to the next rather than whatever the roll gave, and two more ride a storm at
# night: the rain around every view, the torches and their shadow pool, the lightning - the
# heaviest weather this game draws. The greybox arm draws none of it either way.
#
# From v0.18.1 the world is pinned too, and to the heaviest one: Forest on Hills. A sweep at two
# views put Forest at 450k primitives against 176k-327k for the other three landscapes, the
# terrains within 0.2% of each other, and storm the heaviest weather at night (460k). So a
# number here is a floor and not an average, and it is the same world tools/deck_check.sh rides.
#
# The last two are M14's: the main menu with the attract joust riding behind it (two bots, the
# real sim, one full-screen view, the menus drawn and blurred over it). If it misses 60 Hz on
# the Deck, Settings › Display › Menu background: Still is the fallback, and the number says
# whether it should be the Deck's default.
#
# Four runs, not two, from M12: the --greybox arm is half the measurement and
# not an optional extra. "Generated art is cheaper than downloaded art" and
# "the art costs N ms" are both claims about a *difference*, and the only
# honest way to have one is two runs of the same build on the same machine in
# the same minute. Interleave them - A, B, A, B - rather than running all the
# art arms and then all the greybox arms: a sequential pair picks up whatever
# the machine's load was doing between them, which has already reversed the
# sign of a comparison in this project once.
#
# A Deck runs its own panel at 1280x800, so no --resolution is needed there, and
# the profiler drives the riders itself, so no pad has to be claimed.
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
RES="${RES:-1280x800}"
AB="${AB:-1}"
SECONDS_EACH="${SECONDS_EACH:-20}"
SCALE="${SCALE:-1.0}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"
## The road the road arm rides (M21): tools/road_check.sh's.
ROAD_CODE="${ROAD_CODE:-2232-8WVR-937J}"

echo "== frame budget at $RES, ${SECONDS_EACH}s a run, render scale $SCALE"
echo "   logs in $OUT"

run() { # name, players, team, [extra flag]; players 0 measures the menu (M14)
	local name="$1" players="$2" team="$3" extra="${4:-}"
	echo
	echo "-- $name --"
	local what=("--profile=$SECONDS_EACH" "--players=$players" "--team=$team")
	[[ "$players" == "0" ]] && what=("--profile-menu=$SECONDS_EACH")
	# --no-discord: this is the real game with a window, so without it every arm would put a
	# practice match on the profile of whoever has Discord open here (v0.13.6).
	local sky=(--landscape=forest --terrain=hills --weather=clear --time=noon)
	[[ "$name" == *storm* || "$name" == *tourney* ]] \
		&& sky=(--landscape=forest --terrain=hills --weather=storm --time=night)
	[[ "$name" == *tourney* ]] && sky+=(--crowd=final)
	# The Long Road (M21): a road world at the capital - the walled city on its hill in view, the
	# road drawn, a full stand, the spring's crowns - ridden by a pilot. Its world is the road's own.
	[[ "$name" == *road* ]] && sky=("--road=$ROAD_CODE" --road-at=6.last --road-pilot=champion --ready)
	timeout $((SECONDS_EACH + 90)) "$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 \
		-- "${what[@]}" "--render-scale=$SCALE" "${sky[@]}" --world-seed=1818 --mute --no-discord --no-steam $extra \
		>"$OUT/$name.log" 2>&1
	if ! grep -q "^PERF done" "$OUT/$name.log"; then
		echo "   FAILED to produce a report; see $OUT/$name.log"
		grep -E "SCRIPT ERROR|Parse Error" "$OUT/$name.log" | head -3
		return 1
	fi
	grep -E "^PERF (gpu_name|renderer|art|resolution|viewports|scale|frame_|fps_|under_|draw_|window_|view)" \
		"$OUT/$name.log" | sed 's/^PERF /   /'
}

problems=0
run "one-view" 1 1 || problems=$((problems + 1))
run "two-views" 2 2 || problems=$((problems + 1))
run "menu" 0 1 || problems=$((problems + 1))
run "one-view-storm" 1 1 || problems=$((problems + 1))
run "two-views-storm" 2 2 || problems=$((problems + 1))
run "one-view-tourney" 1 1 || problems=$((problems + 1))
run "two-views-tourney" 2 2 || problems=$((problems + 1))
run "one-view-road" 1 1 || problems=$((problems + 1))
if [[ "$AB" != "0" ]]; then
	run "one-view-greybox" 1 1 --greybox || problems=$((problems + 1))
	run "two-views-greybox" 2 2 --greybox || problems=$((problems + 1))
	run "menu-greybox" 0 1 --greybox || problems=$((problems + 1))
	# M29: the hands, as a difference - the same arms with none drawn.
	run "one-view-no-vm" 1 1 --no-viewmodel || problems=$((problems + 1))
	run "two-views-no-vm" 2 2 --no-viewmodel || problems=$((problems + 1))
fi

echo
echo "== what this says"
mean() { grep -m1 "^PERF frame_mean_ms=" "$OUT/$1.log" | cut -d= -f2; }
p99() { grep -m1 "^PERF frame_p99_ms=" "$OUT/$1.log" | cut -d= -f2; }
made() { grep -m1 "^PERF under_60hz_pct=" "$OUT/$1.log" | cut -d= -f2; }

calls() { grep -m1 "^PERF draw_calls=" "$OUT/$1.log" | sed 's/.*draw_calls=\([0-9]*\).*/\1/'; }

for name in one-view two-views menu one-view-storm two-views-storm one-view-tourney two-views-tourney one-view-road \
		one-view-greybox two-views-greybox menu-greybox one-view-no-vm two-views-no-vm; do
	[[ -f "$OUT/$name.log" ]] || continue
	printf '   %-18s mean %s ms · p99 %s ms · %s%% inside 16.67 ms · %s draw calls\n' \
		"$name" "$(mean "$name")" "$(p99 "$name")" "$(made "$name")" "$(calls "$name")"
done

echo
echo "   The 60 Hz budget is 16.67 ms. These numbers are this machine's, and"
echo "   docs/DESIGN.md's target is a Deck's: tools/deck_check.sh measures one."

[[ $problems -eq 0 ]] || exit 1
