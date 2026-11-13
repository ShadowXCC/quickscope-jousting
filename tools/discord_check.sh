#!/usr/bin/env bash
# v0.13.6 Discord check: the native half of Rich Presence loads, binds and tears down.
#
#   1. the Discord autoload is registered, and stays off on a headless run
#   2. qsj_native is built and registers QsjDiscord
#   3. Discord's library is found in native/bin/, every symbol the presence path
#      calls is bound, and a client is made for this game's application id
#   4. one turn of the SDK's loop answers nothing, and stop() tears it all down
#
# A checkout without the build or without Discord's library SKIPs sections 2-4
# rather than failing: both are optional by design (docs/DESIGN.md), and the game
# runs without them.
#
# It never publishes a status - set_presence is not called - so running it cannot
# put anything on the profile of whoever is logged into Discord here. Whether
# Discord takes a real one is answered by the game's own log line,
# "Discord status: shown", on a windowed run with Discord open.
#
#   tools/discord_check.sh

set -uo pipefail

# Every Godot this check starts, killed however we leave (v0.13.2).
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"

timeout 120 "$ROOT/tools/godot.sh" --headless -s res://tools/discord_check.gd >"$OUT/discord.log" 2>&1
code=$?
grep -E "^DISCORD" "$OUT/discord.log" | sed 's/^/   /'

if [[ $code -ne 0 ]] || grep -qE "^DISCORD FAIL|SCRIPT ERROR" "$OUT/discord.log"; then
	grep -E "SCRIPT ERROR" "$OUT/discord.log" | head -5 | sed 's/^/   /'
	echo "discord check: FAIL (exit $code; see $OUT/discord.log)"
	exit 1
fi
if grep -q "^DISCORD SKIP" "$OUT/discord.log"; then
	echo "discord check: PASS (skipped the native half; see above)"
else
	echo "discord check: PASS"
fi
