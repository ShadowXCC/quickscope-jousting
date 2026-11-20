#!/usr/bin/env bash
# Photographs first person (M29) into /tmp/quickscope-fp-shots, in the real arena: the hip view at
# each pass range by day and by night, the lean, a scope-in at 180 ms, the wheel, looking down at
# your own body, the killer's eyes and the bullet cam, a knight shouldering seen through the glass,
# a couch pair on one horse in both splits - the primary through the plate's window and the second
# through its slit, at noon and at night - the second's fall and its ride along in the primary's
# eyes and the chase camera, and the Tinkerer's new rows and the Crosshair page. Windowed, so look
# at `ps` for a running game first. Then look at the pictures.
#
#   tools/fp_shots.sh
#   MODES="solo couch" tools/fp_shots.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-/tmp/quickscope-fp-shots}"
RES="${RES:-1280x800}"
MODES="${MODES:-solo night duel couch couch-night couch-side}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
rm -rf "$OUT"
mkdir -p "$OUT"
for mode in $MODES; do
	args=("--out=$OUT")
	case "$mode" in
		couch-night) args+=("--mode=couch" "--time=night" "--split=night") ;;
		couch-side) args+=("--mode=couch" "--split=side") ;;
		*) args+=("--mode=$mode") ;;
	esac
	settings="$TMP/settings-$mode.json"
	if [[ "$mode" == "couch-side" ]]; then
		printf '{"version": 4, "settings": {"couch_split": 1}}' >"$settings"
	fi
	echo "== fp shots: $mode at $RES"
	timeout 240 "$ROOT/tools/godot.sh" --resolution "$RES" --position 40,40 res://tools/fp_shots.tscn -- \
		"${args[@]}" --no-discord --no-steam --mute "--settings-path=$settings" \
		"--stats-path=$TMP/progression.json" 2>&1 \
		| grep -E "^\[shot\]|^\[fp\]|SCRIPT ERROR|Parse Error" | head -40
	sleep 1
done
echo
ls "$OUT"/*.png 2>/dev/null | wc -l | xargs echo "pictures:"
