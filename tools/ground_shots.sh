#!/usr/bin/env bash
# A sheet of the dressed arena (M13): the lane, the lists, the rails, a tower, a
# pavilion, the wood and the banner.
#
# tools/ground_check.sh cannot see, tools/screenshot.sh only ever stands behind
# the player's own shoulder, and tools/forge_shots.sh draws no arena at all.
# This stands in the real one.
#
#   tools/ground_shots.sh
#   OUT=/tmp/ground RES=1600x1000 tools/ground_shots.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-ground}"
RES="${RES:-1280x800}"
mkdir -p "$OUT"

echo "== ground sheet at $RES into $OUT"
GROUND_OUT="$OUT" "$ROOT/tools/godot.sh" --resolution "$RES" \
	--position 40,40 res://tools/ground_shots.tscn 2>&1 \
	| grep -E "^\[ground\]|SCRIPT ERROR|Parse Error" | head -20

echo
ls -lh "$OUT"/*.png 2>/dev/null || { echo "no views were written"; exit 1; }
