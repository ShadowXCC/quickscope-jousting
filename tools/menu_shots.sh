#!/usr/bin/env bash
# Photographs every menu page at 1280x800 (M14, docs/UI_FLOW.md §7). See tools/menu_shots.gd.
#
#   tools/menu_shots.sh                  # into /tmp/quickscope-menu-shots
#   OUT=/some/dir RES=1920x1080 tools/menu_shots.sh
#   STOP=main-menu tools/menu_shots.sh   # stop after that picture
#
# Runs the real game in a window, on throwaway settings and progression files, with the sound
# logged rather than played, no Discord status, and the stand-in Steam (M23: Wrenfield, with three
# made-up friends) rather than the real one. Then look at every picture: the checks can
# all pass on a menu that looks wrong.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-menu-shots}"
RES="${RES:-1280x800}"
STOP="${STOP:-}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
rm -rf "$OUT"
mkdir -p "$OUT"
echo "== menu shots at $RES into $OUT"
timeout 240 "$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 res://tools/menu_shots.tscn -- \
	"--out=$OUT" "--stop=$STOP" --no-discord --fake-steam=7:Wrenfield --fake-friends=Odo*,Bertrand,Ysolde \
	--audio-log --attract \
	"--settings-path=$TMP/settings.json" "--stats-path=$TMP/progression.json" 2>&1 \
	| grep -E "^\[shot\]|^\[menu\]|^\[attract\]|^\[arena\]|SCRIPT ERROR|Parse Error|ERROR" | head -80
echo
ls "$OUT"/*.png 2>/dev/null | wc -l | xargs echo "pictures:"
