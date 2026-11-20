#!/usr/bin/env bash
# Photographs 2v2 online's pages (M28) at 1280x800 into /tmp/quickscope-team-shots: the queue pages'
# Size and Seat rows, the party (inviting, paired), the couch pair, a solo waiting on a knight, the
# 2v2 ladder and history, the accept prompt for a pair, a couch pair and a knight's partner, the
# Grand Tourney's 2v2 page and lobbies, and a stayer's spared Reckoning. Staged: no service is
# needed. Windowed, so look at `ps` for a running game first. Then look at the pictures.
#
#   tools/team_shots.sh
#   STOP=found-pair tools/team_shots.sh   # stop after one
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-team-shots}"
RES="${RES:-1280x800}"
STOP="${STOP:-}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
rm -rf "$OUT"
mkdir -p "$OUT"
echo "== team shots at $RES into $OUT"
timeout 300 "$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 res://tools/team_shots.tscn -- \
	"--out=$OUT" "--stop=$STOP" --no-discord --fake-steam=7:Wrenfield --mute --attract --no-intro \
	"--settings-path=$TMP/settings.json" "--stats-path=$TMP/progression.json" 2>&1 \
	| grep -E "^\[shot\]|SCRIPT ERROR|Parse Error|ERROR|out of memory" | head -80
echo
ls "$OUT"/*.png 2>/dev/null | wc -l | xargs echo "pictures:"
