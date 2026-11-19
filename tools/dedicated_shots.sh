#!/usr/bin/env bash
# Photographs the pages a player meets on a dedicated server (M24) at 1280x800: the Pavilion and
# its chat, the feed when the other player drops and a knight rides for them, RECONNECTING…, the
# Reckoning after a forfeit, and The Lists after each early end. See tools/dedicated_shots.gd.
#
#   tools/dedicated_shots.sh               # into /tmp/quickscope-dedicated-shots
#   OUT=/some/dir tools/dedicated_shots.sh
#
# One window (the player), plus a headless server and a headless opponent that the tool starts and
# kills itself, all on 127.0.0.1:47970. No Discord status, no Steam, the sound logged rather than
# played, throwaway settings and records. Then look at every picture.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-dedicated-shots}"
RES="${RES:-1280x800}"
TMP="$(mktemp -d)"
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT INT TERM
rm -rf "$OUT"
mkdir -p "$OUT"
echo "== dedicated server shots at $RES into $OUT"
timeout 300 "$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 res://tools/dedicated_shots.tscn -- \
	"--out=$OUT" "--tmp=$TMP" --no-discord --no-steam --audio-log --attract=off --no-intro \
	"--settings-path=$TMP/settings.json" "--stats-path=$TMP/progression.json" 2>&1 \
	| grep -E "^\[shot\]|SCRIPT ERROR|Parse Error" | head -60
# The tool kills what it started; anything a crash left behind goes here.
for pid in $(pgrep -f -- "--orders=$TMP/" ; pgrep -f -- "--settings-path=$TMP/odo-set.json"); do kill "$pid" 2>/dev/null; done
echo
ls "$OUT"/*.png 2>/dev/null | wc -l | xargs echo "pictures:"
