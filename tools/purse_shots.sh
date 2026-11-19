#!/usr/bin/env bash
# The Long Road's purse as pictures (M22): the setup's kit row, the map, the pack, the smith, the
# stable, a merchant, the inn, every event card and a result, every game set, playing and landed, the
# dealer's refusal, a boss's spoils and the end. A real arena in a window; see tools/purse_shots.gd.
#
#   tools/purse_shots.sh
#   STOP=game OUT=/tmp/purse tools/purse_shots.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-purse-shots}"
RES="${RES:-1280x800}"
STOP="${STOP:-}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
rm -rf "$OUT"
mkdir -p "$OUT"
echo "== purse shots at $RES into $OUT"
timeout 900 "$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 res://tools/purse_shots.tscn -- \
	"--out=$OUT" "--only=$STOP" --no-discord --no-steam --audio-log --no-intro --road-pilot=champion \
	"--settings-path=$TMP/settings.json" "--stats-path=$TMP/progression.json" 2>&1 \
	| grep -E "^\[shot\]|^\[road\] (event|game|shop|den|spoils)|SCRIPT ERROR|Parse Error|^ERROR" | head -160
echo
ls "$OUT"/*.png 2>/dev/null | wc -l | xargs echo "pictures:"
