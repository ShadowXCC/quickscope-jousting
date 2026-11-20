#!/usr/bin/env bash
# Photographs Casual and Ranked Joust's pages (M26) at 1280x800 into /tmp/quickscope-queue-shots:
# the tiles, the queue pages in each state, the top 100, a history, the banner, the accept prompt,
# LEAVE QUEUE over a match and the matchmade Reckonings. Staged: no service is needed. Windowed, so
# look at `ps` for a running game first. Then look at the pictures.
#
#   tools/queue_shots.sh
#   STOP=found tools/queue_shots.sh       # stop after one
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-queue-shots}"
RES="${RES:-1280x800}"
STOP="${STOP:-}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
rm -rf "$OUT"
mkdir -p "$OUT"
echo "== queue shots at $RES into $OUT"
timeout 240 "$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 res://tools/queue_shots.tscn -- \
	"--out=$OUT" "--stop=$STOP" --no-discord --fake-steam=7:Wrenfield --mute --attract --no-intro \
	"--settings-path=$TMP/settings.json" "--stats-path=$TMP/progression.json" 2>&1 \
	| grep -E "^\[shot\]|SCRIPT ERROR|Parse Error|ERROR|out of memory" | head -80
echo
ls "$OUT"/*.png 2>/dev/null | wc -l | xargs echo "pictures:"
