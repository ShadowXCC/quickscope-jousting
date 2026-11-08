#!/usr/bin/env bash
# Rides a scripted pass to a kill on the GPU and writes PNGs of it: the HUD at
# range, the HUD closing, the killcam, and the scoreboard.
#
# The manual half of a milestone needs eyes, and a headless harness has none.
# Resolution defaults to the Steam Deck's 1280x800, which is the screen
# docs/DESIGN.md's silhouette-read and HUD-legibility claims are about.
#
#   tools/screenshot.sh                      # 1280x800, first to 1
#   TEAM=2 tools/screenshot.sh               # a 2v2: a second in front (M5)
#   PLAYERS=2 TEAM=2 tools/screenshot.sh     # splitscreen, a couch pair (M6)
#   OUT=/tmp/shots tools/screenshot.sh       # somewhere else
#   RES=1920x1080 tools/screenshot.sh        # a desktop screen
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-shots}"
RES="${RES:-1280x800}"
WINS="${WINS:-1}"
TEAM="${TEAM:-1}"
PLAYERS="${PLAYERS:-1}"
TIMEOUT="${TIMEOUT:-90}"
mkdir -p "$OUT"

echo "== screenshots at $RES into $OUT (${TEAM}v${TEAM}, ${PLAYERS} local)"
"$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 \
	res://tools/screenshot.tscn -- "--out=$OUT" "--wins=$WINS" "--team=$TEAM" \
	"--players=$PLAYERS" "--timeout=$TIMEOUT" 2>&1 \
	| grep -E "^\[shot\]|^\[sim\]|^\[arena\]|SCRIPT ERROR|Parse Error" | head -40

echo
ls -lh "$OUT"/*.png 2>/dev/null || { echo "no screenshots were written"; exit 1; }
