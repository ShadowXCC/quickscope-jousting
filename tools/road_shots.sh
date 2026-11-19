#!/usr/bin/env bash
# M21 road shots: the Long Road photographed in the real game (tools/road_shots.gd) - the tile, the
# setup, the map, a joust, the Reckoning, the ride, the four seasons along the road and at their
# places, a gate and its town, the capital and its ceremony, a stop, a loss, a fall and the epitaph.
#
# Windowed, so it takes focus: check nothing else is running first. It asserts nothing.
# [b]Look at the pictures.[/b]
#
#   tools/road_shots.sh                 # into /tmp/quickscope-road-shots
#   STOP=capital tools/road_shots.sh    # only the shots whose name holds "capital"
#   RES=1920x1080 tools/road_shots.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-road-shots}"
RES="${RES:-1280x800}"
STOP="${STOP:-}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
rm -rf "$OUT"
mkdir -p "$OUT"
echo "== road shots at $RES into $OUT"
timeout 1200 "$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 res://tools/road_shots.tscn -- \
	"--out=$OUT" "--only=$STOP" --no-discord --no-steam --audio-log --no-intro --road-pilot=champion \
	"--settings-path=$TMP/settings.json" "--stats-path=$TMP/progression.json" 2>&1 \
	| grep -E "^\[shot\]|^\[road\] (map|stop|joust|result|town|the end|fallen)|SCRIPT ERROR|Parse Error|^ERROR" | head -160
echo
ls "$OUT"/*.png 2>/dev/null | wc -l | xargs echo "pictures:"
