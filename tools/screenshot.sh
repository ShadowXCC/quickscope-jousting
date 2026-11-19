#!/usr/bin/env bash
# Rides a scripted pass to a kill on the GPU and writes PNGs of it: the HUD at
# range, the HUD closing, the live scope a tick before each shot
# (scoped-fire-<gap>m, v0.18.3), the killcam, and the scoreboard.
#
# The manual half of a milestone needs eyes, and a headless harness has none.
# Resolution defaults to the Steam Deck's 1280x800, which is the screen
# docs/DESIGN.md's silhouette-read and HUD-legibility claims are about.
#
#   tools/screenshot.sh                      # 1280x800, first to 1
#   TEAM=2 tools/screenshot.sh               # a 2v2: a second in front (M5)
#   PLAYERS=2 TEAM=2 tools/screenshot.sh     # splitscreen, a couch pair (M6)
#   BOT=knight tools/screenshot.sh           # against a bot that shoots back (M7)
#   RANGE=1 tools/screenshot.sh              # with the standing dummies out (M7)
#   CAMO=horse_woodland,rifle_walnut \
#     tools/screenshot.sh                    # ride in a chosen camo (M8)
#   ARMORY=1 tools/screenshot.sh             # the armory, both tabs (M8)
#   LOBBY=1 tools/screenshot.sh              # the boot screen and its lobby
#   PAUSE=1 tools/screenshot.sh              # the pause menu, mid-pass (v0.13.1)
#   FALL=1 TEAM=2 tools/screenshot.sh        # a body leaving the horse (v0.18.2)
#   FALL=replay TEAM=2 tools/screenshot.sh   # the same, in the killcam
#   FALL=second TEAM=2 BOT=knight \
#     tools/screenshot.sh                    # then the survivor's kill, replayed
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
BOT="${BOT:-mobile}"
RANGE="${RANGE:-0}"
CAMO="${CAMO:-}"
ARMORY="${ARMORY:-0}"
LOBBY="${LOBBY:-0}"
PAUSE="${PAUSE:-0}"
FALL="${FALL:-0}"
mkdir -p "$OUT"

extra=("--bot=$BOT")
[[ "$RANGE" != "0" ]] && extra+=("--range")
[[ -n "$CAMO" ]] && extra+=("--camo=$CAMO")
[[ "$ARMORY" != "0" ]] && extra+=("--armory")
[[ "$LOBBY" != "0" ]] && extra+=("--lobby")
[[ "$PAUSE" != "0" ]] && extra+=("--pause")
[[ "$FALL" == "replay" ]] && extra+=("--fall-replay")
[[ "$FALL" == "second" ]] && extra+=("--fall-replay" "--second-kill")
[[ "$FALL" != "0" && "$FALL" != "replay" && "$FALL" != "second" ]] && extra+=("--fall")

echo "== screenshots at $RES into $OUT (${TEAM}v${TEAM}, ${PLAYERS} local, bot: ${BOT}$([[ "$RANGE" != "0" ]] && echo ", range")$([[ -n "$CAMO" ]] && echo ", camo: $CAMO")$([[ "$ARMORY" != "0" ]] && echo ", armory")$([[ "$LOBBY" != "0" ]] && echo ", lobby")$([[ "$PAUSE" != "0" ]] && echo ", pause")$([[ "$FALL" != "0" ]] && echo ", fall: $FALL"))"
"$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 \
	res://tools/screenshot.tscn -- "--out=$OUT" "--wins=$WINS" "--team=$TEAM" \
	"--players=$PLAYERS" "--timeout=$TIMEOUT" --no-discord --no-steam "${extra[@]}" 2>&1 \
	| grep -E "^\[shot\]|^\[sim\]|^\[arena\]|SCRIPT ERROR|Parse Error" | head -40

echo
ls -lh "$OUT"/*.png 2>/dev/null || { echo "no screenshots were written"; exit 1; }
