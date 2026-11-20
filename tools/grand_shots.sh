#!/usr/bin/env bash
# Photographs the GRAND TOURNEY (M27) at 1280x800 into /tmp/quickscope-grand-shots: the tile, its page,
# the lobbies, the draw over the menus, the mirrored bracket for a rider, a spectator and a person
# knocked out, the Reckoning, the end pages with the Grand Crown, and the Shelf and the Laurel pair.
# Staged: no service or server is needed. Windowed, so look at `ps` for a running game first. Then look
# at the pictures.
#
#   tools/grand_shots.sh
#   STOP=draw tools/grand_shots.sh        # stop after one
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-grand-shots}"
RES="${RES:-1280x800}"
STOP="${STOP:-}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
rm -rf "$OUT"
mkdir -p "$OUT"
echo "== grand shots at $RES into $OUT"
timeout 300 "$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 res://tools/grand_shots.tscn -- \
	"--out=$OUT" "--stop=$STOP" --no-discord --fake-steam=7:Wrenfield --mute --attract --no-intro \
	"--settings-path=$TMP/settings.json" "--stats-path=$TMP/progression.json" 2>&1 \
	| grep -E "^\[shot\]|SCRIPT ERROR|Parse Error|ERROR|out of memory" | head -80
echo
ls "$OUT"/*.png 2>/dev/null | wc -l | xargs echo "pictures:"
