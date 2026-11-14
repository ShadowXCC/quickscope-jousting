#!/bin/bash
# One arm on the Deck, launched through Steam (tools/deck_check.sh, v0.18.1).
#
#   arm.sh NAME CAP TIMEOUT APPID -- ARGS...
#
# Leaves the arm for the library entry (launch.sh), asks the running Steam to start that entry,
# and waits for gamescope to give it focus. Then it holds the frame limit at CAP, starts the
# telemetry when the profiler starts sampling, and waits for the report.
#
# [b]CAP is the whole difference between the two kinds of arm.[/b] Game Mode caps every game at
# 60 fps by default (GAMESCOPE_FPS_LIMIT on the root window, which Steam sets from the Quick Access
# menu), and under a cap a frame can only read 16.67 ms - which answers "is there headroom" with
# the number that means "cannot tell". So the headroom arms hold it at 0, none, and the shipped
# arms at 60, what a player has. Steam sets the game's own limit as it takes focus, so it is set
# after focus and again when sampling starts, read back at the end, and always put back.
#
# [b]The limit alone does not uncap a game in Game Mode.[/b] gamescope's WSI layer offers no
# vsync-off present mode while tearing is off, and paces even mailbox to the refresh, so the first
# Deck run read a flat 16.67 ms over 1.9 ms of GPU with the limit at 0. So the headroom arms also
# run without that layer (DISABLE_GAMESCOPE_WSI=1, handed to launch.sh in perf/next.env): the game
# presents through Xwayland, which has no-vsync, and gamescope composites its newest frame - how
# every game in Game Mode presented before the layer existed. The shipped arms keep the layer,
# because that is the path a player's frames take.
#
# Prints one line, "ARM <name> ok ..." or "ARM <name> FAIL <why>", for deck_check to read.
set -u
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
cd "$HERE" || exit 1
name="$1"
cap="$2"
limit="$3"
appid="$4"
shift 4
[[ "${1:-}" == "--" ]] && shift
# A non-Steam entry's game id: its appid in the high half, and the "shortcut" type bit.
gameid="$(printf '%u' $(((appid << 32) | 0x02000000)))"
export DISPLAY=:0
log="perf/logs/$name.log"
csv="perf/logs/$name.csv"

prop() { xprop -root "$1" 2>/dev/null | sed -n 's/.* = //p'; }
setcap() { xprop -root -f GAMESCOPE_FPS_LIMIT 32c -set GAMESCOPE_FPS_LIMIT "$1" 2>/dev/null; }
alive() { pgrep -f "$HERE/QuickscopeJousting.x86_64" >/dev/null; }
dead() { ! alive; }
say() { echo "ARM $name $*"; }

orig="$(prop GAMESCOPE_FPS_LIMIT)"
ui="$(prop GAMESCOPE_FOCUSED_APP)"
tele=""
cleanup() {
	[[ -n "$tele" ]] && kill "$tele" 2>/dev/null
	pkill -f "$HERE/QuickscopeJousting.x86_64" 2>/dev/null
	rm -f perf/next.args perf/next.env
	[[ -n "$orig" ]] && setcap "$orig"
}
trap 'cleanup; say "FAIL interrupted"; exit 130' INT TERM HUP

wait_for() { # SECONDS, then a command that succeeds when the wait is over; fails on the timeout
	local until=$((SECONDS + $1))
	shift
	until "$@"; do
		((SECONDS >= until)) && return 1
		sleep 0.2
	done
}
# Ours, or - should Steam name a non-Steam window differently - anything but its own UI while the
# game is running. Which one it was is reported.
focused() {
	local now
	now="$(prop GAMESCOPE_FOCUSED_APP)"
	[[ "$now" == "$appid" ]] || { alive && [[ -n "$now" && "$now" != "$ui" ]]; }
}
sampling_or_dead() { grep -q '^\[perf\] sampling' "$log" 2>/dev/null || grep -q '^EXIT ' "$log" 2>/dev/null; }
reported_or_dead() { grep -qE '^(PERF done|EXIT )' "$log" 2>/dev/null || dead; }

mkdir -p perf/logs
rm -f "$log" "$csv"
if alive; then
	say "FAIL the game is already running on the Deck"
	exit 1
fi
{
	echo "$name"
	printf '%s\n' "$@"
} >perf/next.args
wsi="on"
if [[ "$cap" == "0" ]]; then
	echo "DISABLE_GAMESCOPE_WSI=1" >perf/next.env
	wsi="off"
else
	rm -f perf/next.env
fi
steam "steam://rungameid/$gameid" >/dev/null 2>&1 </dev/null &
disown

if ! wait_for 60 focused; then
	say "FAIL Steam did not start the game, or never focused it (focused: $(prop GAMESCOPE_FOCUSED_APP))"
	cleanup
	exit 1
fi
focus="$(prop GAMESCOPE_FOCUSED_APP)"
setcap "$cap"
if ! wait_for 180 sampling_or_dead || ! grep -q '^\[perf\] sampling' "$log"; then
	say "FAIL the profiler never started sampling; see the log"
	cleanup
	exit 1
fi
setcap "$cap"
./telemetry.sh "$log" "$csv" &
tele=$!
if ! wait_for "$limit" reported_or_dead; then
	say "FAIL no report inside ${limit}s"
	cleanup
	exit 1
fi
cap_end="$(prop GAMESCOPE_FPS_LIMIT)"
focus_end="$(prop GAMESCOPE_FOCUSED_APP)"
wait "$tele" 2>/dev/null
tele=""
wait_for 30 dead || pkill -f "$HERE/QuickscopeJousting.x86_64"
rm -f perf/next.args perf/next.env
[[ -n "$orig" ]] && setcap "$orig"
if ! grep -q '^PERF done' "$log"; then
	say "FAIL the game exited without a report"
	exit 1
fi
say "ok cap=$cap cap_end=$cap_end wsi=$wsi focus=$focus focus_end=$focus_end appid=$appid"
