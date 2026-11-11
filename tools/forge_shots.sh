#!/usr/bin/env bash
# A figure sheet of the generated combatants (M12): one mount, five angles.
#
# The checks in tools/forge_check.sh cannot see, and tools/screenshot.sh only
# ever stands behind the player's own shoulder. This frames the animal.
#
#   tools/forge_shots.sh
#   CAMO=horse_woodland tools/forge_shots.sh
#   OUT=/tmp/figures RES=1600x1000 tools/forge_shots.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-figures}"
RES="${RES:-1280x800}"
CAMO="${CAMO:-}"
mkdir -p "$OUT"

echo "== figure sheet at $RES into $OUT${CAMO:+ (camo: $CAMO)}"
FIGURE_OUT="$OUT" CAMO="$CAMO" "$ROOT/tools/godot.sh" --resolution "$RES" \
	--position 40,40 res://tools/forge_shots.tscn 2>&1 \
	| grep -E "^\[figure\]|SCRIPT ERROR|Parse Error" | head -20

echo
ls -lh "$OUT"/*.png 2>/dev/null || { echo "no figures were written"; exit 1; }
