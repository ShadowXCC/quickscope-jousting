#!/usr/bin/env bash
# Photographs the tourney (M20, docs/UI_FLOW.md §4.11) at 1280x800: the tile and the setup, the
# draw, a Reckoning, the bracket animating in and scouted, the brackets at 4, 8, 16 and 32, your
# road, the ceremony, the spoils and the trophy shelf. See tools/tourney_shots.gd.
#
#   tools/tourney_shots.sh               # into /tmp/quickscope-tourney-shots
#   OUT=/some/dir tools/tourney_shots.sh
#
# A real tourney in a window, ridden by a pilot, on throwaway settings and progression files. Then
# look at every picture: every check here can pass on a bracket that looks wrong.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-tourney-shots}"
RES="${RES:-1280x800}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
rm -rf "$OUT"
mkdir -p "$OUT"
echo "== tourney shots at $RES into $OUT"
timeout 900 "$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 res://tools/tourney_shots.tscn -- \
	"--out=$OUT" --no-discord --no-steam --audio-log --no-intro --tourney-pilot=champion \
	"--settings-path=$TMP/settings.json" "--stats-path=$TMP/progression.json" 2>&1 \
	| grep -E "^\[shot\]|^\[tourney\]|SCRIPT ERROR|Parse Error|^ERROR" | head -120
echo
ls "$OUT"/*.png 2>/dev/null | wc -l | xargs echo "pictures:"
