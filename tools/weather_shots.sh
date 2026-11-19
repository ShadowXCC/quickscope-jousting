#!/usr/bin/env bash
# M18's picture: all sixteen hours and weathers from the views a player and the menus have, at
# 1280x800, with a contact sheet per view (sheet-*.png): times down, weathers across. Storms are
# shot between flashes and again on one (storm-flash).
#
# Every check in tools/weather_check.sh can pass on weather that looks wrong. Look at these.
#
#   tools/weather_shots.sh
#   OUT=/tmp/w ONLY=night tools/weather_shots.sh     # just the combinations whose name has "night"

set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-weather}"
RES="${RES:-1280x800}"
mkdir -p "$OUT"

echo "== weather sheet at $RES into $OUT"
WEATHER_OUT="$OUT" WEATHER_ONLY="${ONLY:-}" timeout 900 "$ROOT/tools/godot.sh" --resolution "$RES" \
	--position 40,40 res://tools/weather_shots.tscn -- --no-discord --no-steam 2>&1 \
	| grep -E "^\[weather\]|SCRIPT ERROR|Parse Error" | head -40

echo
ls "$OUT"/sheet-*.png 2>/dev/null || { echo "no views were written"; exit 1; }
