#!/usr/bin/env bash
# Frame time, GPU budget and power on a real Steam Deck, over SSH (v0.18.1).
#
# docs/DESIGN.md has scheduled Deck profiling since M4 and set the target - 1v1 at 60 fps at
# 1280x800, 2P splitscreen at 60 fps with resolution scaling - and for eight milestones the number
# was owed, because the instrument shipped in the build and nobody ran it on the hardware. This
# runs it: it exports the Linux build, copies it to the Deck, adds it to the Deck's library as a
# non-Steam game once, and has Steam launch every arm in Game Mode, the way a player launches it.
# Each run prints its PERF lines (scripts/client/frame_profiler.gd) beside the Deck's own sensors
# (tools/deck/telemetry.sh), and tools/deck_report.py turns them into one table.
#
#   tools/deck_check.sh                     # every arm once
#   QUICK=1 tools/deck_check.sh             # the six baseline arms only
#   PASSES=3 RECORD=1 tools/deck_check.sh   # the full measurement, appended to docs/perf/deck.tsv
#   ONLY=two-views,two-views-storm tools/deck_check.sh
#   DECK=deck@steamdeck NO_EXPORT=1 tools/deck_check.sh
#
# Run it at the milestones that change what is drawn - viewports, art, the world, the sky and
# weather, lights, the menus' backdrop - not at every one.
#
# What it needs: key-based SSH to the Deck, the Deck in Game Mode with Steam up, on its charger,
# and nothing else running on it. It installs nothing on either machine and needs no root. What
# it leaves on the Deck, and how to take it off, is in SYSTEM_CHANGES.md.
#
# [b]Every arm rides the same world[/b], the heaviest: Forest on Hills from seed 1818 (the sweep
# is in tools/perf_check.sh's header), so a number is a floor, and the same world perf_check
# rides on the desktop. Interleaved A, B, A, B as perf_check argues, and one throwaway run first
# so the shader caches are warm.
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DECK="${DECK:-deck@192.168.1.90}"
SECONDS_EACH="${SECONDS_EACH:-20}"
PASSES="${PASSES:-1}"
QUICK="${QUICK:-0}"
ONLY="${ONLY:-}"
RECORD="${RECORD:-0}"
NO_EXPORT="${NO_EXPORT:-0}"
OUT="${OUT:-$(mktemp -d)}"
# The Deck's home-relative folder, and the library entry's name (and file).
DIR="QuickscopeJousting"
ENTRY="Quickscope Jousting"
RSH="ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=5"
SSH=($RSH "$DECK")
# The game, as pgrep -f sees it - bracketed, so the pattern never matches the remote shell that
# carries it (which would let a cleanup kill itself before it put the frame limit back).
GAME_RE="$DIR/[Q]uickscopeJousting.x86_64"
mkdir -p "$OUT"

remote() { "${SSH[@]}" "$@"; }
die() {
	echo "deck check: FAIL $*" >&2
	exit 1
}

# [b]However this ends, the Deck is left as it was found[/b]: no game running, the frame limit
# back, and no arm waiting to hijack the library entry the next time somebody taps it.
cleanup() {
	remote "pkill -f '$GAME_RE'; rm -f '$DIR/perf/next.args' '$DIR/perf/next.env';
		[ -n '${ORIG_CAP:-}' ] && DISPLAY=:0 xprop -root -f GAMESCOPE_FPS_LIMIT 32c \
			-set GAMESCOPE_FPS_LIMIT '${ORIG_CAP:-}'" >/dev/null 2>&1 || true
}

WORLD=(--world-seed=1818 --landscape=forest --terrain=hills)
NOON=(--weather=clear --time=noon)
NIGHT=(--weather=clear --time=night)
STORM=(--weather=storm --time=night)
ONE=(--players=1 --team=1)
TWO=(--players=2 --team=2)

# name | frame limit (0 none, 60 the Deck's default) | the arm's flags. The first six are QUICK.
ARMS=(
	"one-view|0|${ONE[*]} ${NOON[*]}"
	"one-view-greybox|0|${ONE[*]} ${NOON[*]} --greybox"
	"two-views|0|${TWO[*]} ${NOON[*]}"
	"two-views-greybox|0|${TWO[*]} ${NOON[*]} --greybox"
	"menu|0|MENU"
	"menu-greybox|0|MENU --greybox"
	"one-view-medium|0|${ONE[*]} ${NOON[*]} --quality=medium"
	"one-view-low|0|${ONE[*]} ${NOON[*]} --quality=low"
	"two-views-medium|0|${TWO[*]} ${NOON[*]} --quality=medium"
	"two-views-low|0|${TWO[*]} ${NOON[*]} --quality=low"
	"two-views-s85|0|${TWO[*]} ${NOON[*]} --render-scale=0.85"
	"two-views-s70|0|${TWO[*]} ${NOON[*]} --render-scale=0.7"
	"one-view-night|0|${ONE[*]} ${NIGHT[*]}"
	"two-views-night|0|${TWO[*]} ${NIGHT[*]}"
	"two-views-night-notorch|0|${TWO[*]} ${NIGHT[*]} --torch-shadows=off"
	"two-views-storm|0|${TWO[*]} ${STORM[*]}"
	"two-views-storm-reduced|0|${TWO[*]} ${STORM[*]} --weather-fx=reduced"
	"two-views-tourney|0|${TWO[*]} ${STORM[*]} --crowd=final"
	"one-view-road|0|${ONE[*]} --road=2232-8WVR-937J --road-at=6.last --road-pilot=champion --ready"
	"one-view-shipped|60|${ONE[*]} ${NOON[*]} --profile-shipped"
	"two-views-shipped|60|${TWO[*]} ${NOON[*]} --profile-shipped"
	"menu-shipped|60|MENU --profile-shipped"
)
[[ "$QUICK" == "1" ]] && ARMS=("${ARMS[@]:0:6}")
if [[ -n "$ONLY" ]]; then
	keep=()
	for arm in "${ARMS[@]}"; do
		[[ ",$ONLY," == *",${arm%%|*},"* ]] && keep+=("$arm")
	done
	ARMS=("${keep[@]}")
	[[ ${#ARMS[@]} -gt 0 ]] || die "ONLY=$ONLY names no arm"
fi

# --- Pre-flight ---

echo "== deck check: $DECK, ${#ARMS[@]} arm(s) x $PASSES pass(es), ${SECONDS_EACH}s each"
echo "   logs in $OUT"
remote true 2>/dev/null || die "cannot reach $DECK over SSH (is it awake, and on the network?)"
remote 'export DISPLAY=:0
	{ pgrep -x gamescope-wl || pgrep -x gamescope; } >/dev/null && echo "gamescope=1" || echo "gamescope=0"
	pgrep -x steam >/dev/null && echo "steam=1" || echo "steam=0"
	echo "focused=$(xprop -root GAMESCOPE_FOCUSED_APP 2>/dev/null | sed -n "s/.* = //p")"
	echo "cap=$(xprop -root GAMESCOPE_FPS_LIMIT 2>/dev/null | sed -n "s/.* = //p")"
	echo "ac=$(cat /sys/class/power_supply/ACAD/online 2>/dev/null)"
	echo "free_mb=$(df -Pm ~ | awk "NR==2 { print \$4 }")"
	echo "model=$(cat /sys/class/dmi/id/product_name 2>/dev/null)"
	. /etc/os-release; echo "steamos=$VERSION_ID ($BUILD_ID)"
	echo "kernel=$(uname -r)"
	echo "mesa=$(pacman -Q vulkan-radeon 2>/dev/null | cut -d" " -f2)"
	echo "gamescope_version=$(pacman -Q gamescope 2>/dev/null | cut -d" " -f2)"
	echo "glibc=$(ldd --version | head -n 1 | awk "{ print \$NF }")"
	echo "battery_wh=$(awk "{ printf \"%.1f\", \$1 / 1000000 }" /sys/class/power_supply/BAT1/energy_full 2>/dev/null)"
	pgrep -f "'"$GAME_RE"'" >/dev/null && echo "ours_running=1" || echo "ours_running=0"
' >"$OUT/env.txt" 2>&1 || die "could not read the Deck's state"
env_of() { grep -m1 "^$1=" "$OUT/env.txt" | cut -d= -f2-; }
[[ "$(env_of gamescope)" == "1" ]] || die "the Deck is not in Game Mode (no gamescope session)"
[[ "$(env_of steam)" == "1" ]] || die "Steam is not running on the Deck"
[[ "$(env_of ac)" == "1" ]] || die "the Deck is on battery: plug it in, so its power draw is not also its battery"
(($(env_of free_mb) > 1024)) || die "less than 1 GB free on the Deck"
[[ "$(env_of ours_running)" == "1" ]] && die "Quickscope Jousting is already running on the Deck: close it first"
# 769 is Steam's own interface. Anything else is somebody playing something.
focused="$(env_of focused)"
[[ -z "$focused" || "$focused" == "0" || "$focused" == "769" ]] \
	|| die "something else has the Deck's screen (app $focused): close it first"
ORIG_CAP="$(env_of cap)"
[[ -n "$ORIG_CAP" ]] || die "cannot read gamescope's frame limit (GAMESCOPE_FPS_LIMIT on :0)"
trap 'cleanup' EXIT
trap 'echo; echo "deck check: interrupted"; exit 130' INT TERM
echo "   $(env_of model) · SteamOS $(env_of steamos) · RADV $(env_of mesa) · gamescope $(env_of gamescope_version)"

# --- Build and copy ---

if [[ "$NO_EXPORT" != "1" ]]; then
	echo "== exporting the Linux build"
	"$ROOT/tools/export.sh" Linux >"$OUT/export.log" 2>&1 || die "the export failed; see $OUT/export.log"
fi
[[ -x "$ROOT/export/linux/QuickscopeJousting.x86_64" ]] || die "no Linux export in export/linux"
echo "== copying it to the Deck"
rsync -a --info=stats0 -e "$RSH" "$ROOT/export/linux/" "$DECK:$DIR/" || die "rsync of the build failed"
rsync -a -e "$RSH" "$ROOT/tools/deck/arm.sh" "$ROOT/tools/deck/telemetry.sh" \
	"$ROOT/tools/deck/shortcut.py" "$DECK:$DIR/" || die "rsync of the Deck scripts failed"
rsync -a -s -e "$RSH" "$ROOT/tools/deck/launch.sh" "$DECK:$DIR/$ENTRY" || die "rsync of the launcher failed"

# --- The library entry, once ---

appid() { remote "python3 -I '$DIR/shortcut.py' \"\$HOME/$DIR/$ENTRY\""; }
APPID="$(appid)"
if [[ -z "$APPID" ]]; then
	echo "== adding \"$ENTRY\" to the Deck's library"
	# What steamos-add-to-steam does, without its file-type check - which on SteamOS 3.9 names a
	# script text/x-shellscript and then refuses it for not being application/x-shellscript.
	remote "touch /tmp/addnonsteamgamefile && DISPLAY=:0 timeout 30 steam \"steam://addnonsteamgame/\$(python3 -I -c \
		'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=\"\"))' \"\$HOME/$DIR/$ENTRY\")\"" \
		>"$OUT/add.log" 2>&1 </dev/null
	for _ in $(seq 1 30); do
		APPID="$(appid)"
		[[ -n "$APPID" ]] && break
		sleep 1
	done
	[[ -n "$APPID" ]] || die "Steam did not add the entry (see $OUT/add.log). On the Deck, in Desktop
   Mode, right-click ~/$DIR/$ENTRY and choose Add to Steam, then run this again."
fi
echo "   library entry: appid $APPID"

# --- The arms ---

run_arm() { # pass, "name|cap|flags", [seconds]
	local pass="$1" name cap flags secs="${3:-$SECONDS_EACH}"
	IFS='|' read -r name cap flags <<<"$2"
	local what="--profile=$secs"
	if [[ "$flags" == MENU* ]]; then
		what="--profile-menu=$secs"
		flags="${flags#MENU}"
	fi
	local dir="$OUT/$pass"
	mkdir -p "$dir"
	# shellcheck disable=SC2086 # the flags are one word each by construction
	local line
	line="$(remote "'$DIR/arm.sh' '$name' '$cap' '$((secs + 150))' '$APPID' -- $what ${WORLD[*]} $flags" \
		2>&1 | grep -m1 "^ARM ")"
	rsync -a -e "$RSH" "$DECK:$DIR/perf/logs/$name.log" "$DECK:$DIR/perf/logs/$name.csv" "$dir/" \
		>/dev/null 2>&1
	echo "$line" >>"$dir/arms.txt"
	printf '   %-26s %s\n' "$name" "${line#ARM $name }"
	[[ "$line" == *" ok "* ]]
}

echo "== warming the shader caches (thrown away)"
run_arm warmup "two-views-storm|0|${TWO[*]} ${STORM[*]}" 8 || echo "   (the warm-up failed; carrying on)"

problems=0
for pass in $(seq 1 "$PASSES"); do
	echo "== pass $pass of $PASSES"
	for arm in "${ARMS[@]}"; do
		run_arm "pass$pass" "$arm" || problems=$((problems + 1))
	done
done

# --- The table ---

echo
args=("$OUT")
[[ "$RECORD" == "1" ]] && args+=(--record "$ROOT/docs/perf/deck.tsv")
python3 "$ROOT/tools/deck_report.py" "${args[@]}" --history "$ROOT/docs/perf/deck.tsv" \
	--version "$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/project.godot")" \
	--commit "$(git -C "$ROOT" rev-parse --short HEAD)" || problems=$((problems + 1))

if [[ $problems -eq 0 ]]; then
	echo "deck check: PASS"
else
	echo "deck check: FAIL ($problems problem(s))"
	exit 1
fi
