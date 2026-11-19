#!/usr/bin/env bash
# M17's picture: the twelve worlds from eight views each, plus the endless mode's road, at
# 1280x800, and a contact sheet per view (sheet-*.png) with all twelve side by side.
#
# Every check in tools/world_check.sh can pass on a world that looks wrong. Look at these.
#
#   tools/world_shots.sh
#   OUT=/tmp/w WORLD_ONLY=valley tools/world_shots.sh     # just the worlds whose name has "valley"

set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-world}"
RES="${RES:-1280x800}"
mkdir -p "$OUT"

echo "== world sheet at $RES into $OUT"
WORLD_OUT="$OUT" WORLD_ONLY="${WORLD_ONLY:-}" timeout 600 "$ROOT/tools/godot.sh" --resolution "$RES" \
	--position 40,40 res://tools/world_shots.tscn -- --no-discord --no-steam 2>&1 \
	| grep -E "^\[world\]|SCRIPT ERROR|Parse Error" | head -30

echo
ls "$OUT"/sheet-*.png 2>/dev/null || { echo "no views were written"; exit 1; }
