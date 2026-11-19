#!/usr/bin/env bash
# Real Steam on this machine (M23) - run only when asked: the player's Steam friends see them
# "playing Spacewar" for the minute it takes, and it reads the Steam Web API key.
#
# What one account can prove (two accounts, PC against the Deck, are tested by hand):
#   - GodotSteam starts Steam as app 480 and hosts a real Steam session, which opens a real lobby
#   - that lobby's top half is LobbyCode.LOBBY_HIGH, so its code is eight characters and decodes
#   - a Web API ticket for app 480 verifies, or does not, against Steam's Web API with a user key -
#     the proof docs/DESIGN.md asks M23 for first, since Steam's docs disagree
#
# The key is read from .secrets/steam_web_api_key (gitignored), passed to curl from the file so it
# never appears on a command line, and sent only to api.steampowered.com. What this prints holds no
# key, name or SteamID; the full game log in OUT is the game's own, whose [net] lines name SteamIDs
# as every Steam session's do.
#
#   tools/steam_live_check.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KEY_FILE="${KEY_FILE:-$ROOT/.secrets/steam_web_api_key}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"
TICKET="$OUT/ticket"
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; rm -f "$TICKET" "$OUT/answer.json"; }
trap cleanup EXIT INT TERM

if ! pgrep -x steam >/dev/null && ! pgrep -f "steamrt64/steam" >/dev/null; then
	echo "steam live check: Steam is not running"
	exit 1
fi
echo "== steam live check; logs in $OUT"
"$ROOT/tools/godot.sh" --headless res://tools/steam_live.tscn -- --steam --no-discord \
	"--ticket-out=$TICKET" >"$OUT/live.log" 2>&1 &
game=$!

# Wait for the ticket, then verify it while the game still holds it.
for _ in $(seq 1 150); do
	[[ -f "$TICKET" ]] && break
	kill -0 $game 2>/dev/null || break
	sleep 0.2
done
verified="skipped"
if [[ -f "$TICKET" ]]; then
	read -r identity hex steam_id <"$TICKET"
	if [[ -s "$KEY_FILE" ]]; then
		# The key goes to curl on stdin, trimmed of a stray newline, never on a command line.
		tr -d '[:space:]' <"$KEY_FILE" | curl -sS -G "https://api.steampowered.com/ISteamUserAuth/AuthenticateUserTicket/v1/" \
			--data-urlencode "key@-" --data-urlencode "appid=480" \
			--data-urlencode "ticket=$hex" --data-urlencode "identity=$identity" \
			-o "$OUT/answer.json" -w "%{http_code}" >"$OUT/http.txt" 2>"$OUT/curl.err"
		verified="$(python3 - "$OUT/answer.json" "$steam_id" "$(cat "$OUT/http.txt")" <<'EOF'
import json, sys
path, steam_id, http = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    data = json.load(open(path)).get("response", {})
except Exception:
    print(f"no JSON (HTTP {http})"); sys.exit()
params, error = data.get("params", {}), data.get("error", {})
if params.get("result") == "OK":
    same = params.get("steamid") == steam_id
    print("VERIFIED" + ("" if same else " but for another SteamID"))
elif error:
    print(f"REFUSED: {error.get('errorcode')} {error.get('errordesc')} (HTTP {http})")
else:
    print(f"no answer (HTTP {http})")
EOF
)"
	else
		verified="no key at $KEY_FILE"
	fi
	rm -f "$TICKET"
fi
wait $game
grep "^LIVE" "$OUT/live.log"
echo "LIVE web api: $verified"
if grep -q "^LIVE PASS" "$OUT/live.log"; then
	echo "steam live check: PASS (ticket: $verified)"
else
	echo "steam live check: FAIL"
	exit 1
fi
