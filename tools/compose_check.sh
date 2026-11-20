#!/usr/bin/env bash
# M25's local done-when: the whole online flow on Docker Compose, with the same images Azure runs.
#
#   1  up: SQL Server, the migration, the service (healthy); the schema's user cannot change it
#   2  sign-in: a (stand-in) Steam ticket becomes a token; an old build is told to update
#   3  admin: the dev admin token; the queues' switches; a ban refuses a sign-in
#   4  a test server: started through the Docker socket, ready on its signed note, its address
#      handed out only then; the cold start measured
#   5  two headless clients ride a match on it with the service's tickets, at 80 ms / 5%
#   6  the result: one digest on both clients and in the service's record, a win and a loss, the
#      player's own history; the keys gone
#   7  the janitor (no database) removes the finished server; an admin stop voids a live one
#
#   tools/compose_check.sh                 # brings Compose up if it is not, leaves it up
#   DOWN=1 tools/compose_check.sh          # and takes it down after
#   SECTIONS="1 4 5" tools/compose_check.sh
#
# Needs Docker. Nothing here talks to Steam or Azure: Steam is the service's local stand-in
# (Steam__Fake), Entra is the dev admin key, Container Instances is Docker.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="$ROOT/tools/godot.sh"
SCENE="res://tests/net/dedicated_check.tscn"
SECTIONS="${SECTIONS:-1 2 3 4 5 6 7}"
OUT="${OUT:-$(mktemp -d)}"
DELAY="${DELAY:-40}"
JITTER="${JITTER:-8}"
LOSS="${LOSS:-5}"
SEED="${SEED:-20261119}"
U="http://127.0.0.1:${QSJ_SERVICE_PORT:-48080}"
BUILD="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/project.godot")"
mkdir -p "$OUT"
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM

fails=0
bad() { echo "FAIL $1"; fails=$((fails+1)); }
good() { echo "ok   $1"; }
expect() { if eval "$1"; then good "$2"; else bad "$2"; fi; }
want() { [[ " $SECTIONS " == *" $1 "* ]]; }

echo "== compose check: build $BUILD; logs in $OUT"
[[ "$(docker inspect -f '{{.State.Health.Status}}' qsj-service-1 2>/dev/null)" == healthy ]] || "$ROOT/tools/compose.sh" up >"$OUT/up.log" 2>&1
set -a; . "$ROOT/deploy/compose/.env"; set +a

# api <method> <path> [json] [token]: prints "<status> <body>".
api() {
	local args=(-sS -o "$OUT/body" -w '%{http_code}' -X "$1" "$U$2" -H 'content-type: application/json')
	[[ -n "${3:-}" ]] && args+=(-d "$3")
	[[ -n "${4:-}" ]] && args+=(-H "authorization: Bearer $4")
	local code; code=$(curl "${args[@]}")
	echo "$code $(cat "$OUT/body")"
}
# field <json> <python expression on d>
field() { python3 -c "import json,sys; d=json.loads(sys.argv[1]); print($2)" "$1" 2>/dev/null; }
sqlq() {
	docker exec qsj-sql-1 /opt/mssql-tools18/bin/sqlcmd -C -S localhost -d qsj -U "$1" -P "$2" -h -1 -W -b -Q "SET NOCOUNT ON; $3" 2>&1
}
ANN=76561190000000001
BO=76561190000000002
MAL=76561190000000003

# --- 1: up ---
if want 1; then
	echo; echo "== 1. up"
	expect '[[ "$(curl -fsS $U/healthz)" == ok ]]' "the service answers its health check"
	mig=$(docker inspect -f '{{.State.ExitCode}}' qsj-migrate-1 2>/dev/null)
	expect '[[ $mig == 0 ]]' "the migration ran and exited 0"
	tables=$(sqlq qsj_service "$QSJ_SQL_SERVICE_PASSWORD" "SELECT COUNT(*) FROM sys.tables WHERE name IN ('Players','Matches','MatchPlayers','Bans','ServerNotes','AdminActions','Settings','Ratings')" | tr -d '[:space:]')
	expect '[[ $tables == 8 ]]' "the service's login sees the schema's eight tables ($tables)"
	drop=$(sqlq qsj_service "$QSJ_SQL_SERVICE_PASSWORD" "DROP TABLE Settings")
	expect '[[ $drop == *"permission"* || $drop == *"does not exist or you do not have"* ]]' "the service's login cannot drop a table"
fi

# --- 2: sign-in ---
if want 2; then
	echo; echo "== 2. sign-in"
	r=$(api POST /v1/auth/steam "{\"ticket\":\"fake:$ANN:Ann\",\"build\":\"$BUILD\"}")
	ANN_TOKEN=$(field "${r#* }" "d['token']")
	expect '[[ ${r%% *} == 200 && -n $ANN_TOKEN ]]' "Ann signs in with a Steam ticket and gets a token"
	r=$(api GET /v1/me "" "$ANN_TOKEN")
	expect '[[ $(field "${r#* }" "d[\"persona\"]") == Ann ]]' "the token reads Ann back"
	r=$(api POST /v1/auth/steam "{\"ticket\":\"fake:$BO:Bo\",\"build\":\"0.24.0\"}")
	expect '[[ ${r%% *} == 426 && "$(field "${r#* }" "d[\"message\"]")" == "Update the game." ]]' "an older build: \"Update the game.\""
	r=$(api POST /v1/auth/steam "{\"ticket\":\"fake:$BO:Bo\",\"build\":\"$BUILD\"}")
	expect '[[ ${r%% *} == 200 ]]' "Bo signs in"
fi

# --- 3: admin ---
r=$(api POST /v1/admin/dev-token "{\"key\":\"$QSJ_ADMIN_DEV_KEY\"}")
ADMIN=$(field "${r#* }" "d['token']")
if want 3; then
	echo; echo "== 3. admin"
	expect '[[ -n $ADMIN ]]' "the dev admin key buys an admin token (local only)"
	expect '[[ $(api GET /v1/admin/whoami "" "${ANN_TOKEN:-x}" | cut -d" " -f1) == 401 ]]' "a player's token is no admin's"
	r=$(api PUT /v1/admin/queues/ranked '{"open":false,"message":"Closed for the night."}' "$ADMIN")
	r=$(api GET /v1/status)
	expect '[[ "$(field "${r#* }" "d[\"queues\"][\"ranked\"][\"message\"]")" == "Closed for the night." ]]' "a queue's switch shows on the status"
	api PUT /v1/admin/queues/ranked '{"open":false,"message":"Not open yet."}' "$ADMIN" >/dev/null
	api POST /v1/admin/bans "{\"steam_id\":\"$MAL\",\"reason\":\"compose check\"}" "$ADMIN" >/dev/null
	r=$(api POST /v1/auth/steam "{\"ticket\":\"fake:$MAL:Mal\",\"build\":\"$BUILD\"}")
	expect '[[ ${r%% *} == 403 ]]' "a banned account cannot sign in"
	api DELETE "/v1/admin/bans/$MAL" "" "$ADMIN" >/dev/null
	r=$(api POST /v1/auth/steam "{\"ticket\":\"fake:$MAL:Mal\",\"build\":\"$BUILD\"}")
	expect '[[ ${r%% *} == 200 ]]' "unbanned, they can"
fi

# --- 4: a test server ---
MATCH=""
if want 4 || want 5 || want 6; then
	echo; echo "== 4. a test server"
	t0=$(date +%s.%N)
	r=$(api POST /v1/admin/servers "{\"accounts\":[\"$ANN\",\"$BO\"],\"mode\":\"ranked\",\"wins\":1,\"world_seed\":24}" "$ADMIN")
	MATCH=$(field "${r#* }" "d['match']")
	ANN_TICKET=$(field "${r#* }" "d['tickets']['$ANN']")
	BO_TICKET=$(field "${r#* }" "d['tickets']['$BO']")
	expect '[[ ${r%% *} == 200 && $MATCH == m-* ]]' "the service starts a server for $MATCH"
	expect '[[ -n $(docker ps -q --filter name=qsj-$MATCH) ]]' "a container qsj-$MATCH runs from qsj-server:$BUILD"
	addr=""; state=""
	for _ in $(seq 1 120); do
		r=$(api GET "/v1/admin/matches/$MATCH" "" "$ADMIN")
		state=$(field "${r#* }" "d['summary']['state']")
		[[ $state == ready ]] && { addr=$(field "${r#* }" "d['summary']['address']"); break; }
		sleep 0.25
	done
	t1=$(date +%s.%N)
	expect '[[ $state == ready && $addr == 127.0.0.1:* ]]' "it says it is ready, signed; the address is $addr"
	echo "     cold start, request to ready: $(python3 -c "print(f'{$t1 - $t0:.1f}')") s (the image is local; on Azure the pull dominates)"
	# The service records ready before it answers, so the server's own line comes a moment later.
	for _ in $(seq 1 20); do docker logs "qsj-$MATCH" 2>&1 | grep -q "^\[ready\] delivered: HTTP 200" && break; sleep 0.25; done
	expect 'docker logs qsj-$MATCH 2>&1 | grep -q "^\[ready\] delivered: HTTP 200"' "the server's ready note was taken"
	HOST=${addr%:*}; SPORT=${addr#*:}
fi

# --- 5: ride ---
if want 5 && [[ -n $MATCH ]]; then
	echo; echo "== 5. two clients ride it, $((DELAY * 2)) ms / $LOSS%"
	link=("--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS" "--seed=$SEED")
	for who in Ann Bo; do
		tk=$ANN_TICKET; tg=0; [[ $who == Bo ]] && { tk=$BO_TICKET; tg=2; }
		"$GODOT" --headless "$SCENE" -- "--name=$who" "--ticket=$tk" "--host=$HOST" "--port=$SPORT" "${link[@]}" \
			"--stats-path=$OUT/${who}_stats.json" "--settings-path=$OUT/${who}_settings.json" \
			--no-discord --no-steam --mute --expect=complete "--target=$tg" --timeout=300 >"$OUT/$who.log" 2>&1 &
		eval "${who}_pid=$!"
	done
	wait "$Ann_pid"; wait "$Bo_pid"
	for who in Ann Bo; do
		expect 'grep -q "^DEDI ${who^^} PASS" "$OUT/$who.log"' "$who rode to the end with the service's ticket"
	done
fi

# --- 6: the result ---
if want 6 && [[ -n $MATCH ]]; then
	echo; echo "== 6. the result"
	r=""; state=""
	for _ in $(seq 1 60); do
		r=$(api GET "/v1/admin/matches/$MATCH" "" "$ADMIN")
		state=$(field "${r#* }" "d['summary']['state']")
		[[ $state == concluded || $state == void ]] && break
		sleep 0.5
	done
	body="${r#* }"
	expect '[[ $state == concluded ]]' "the service took the result ($state, $(field "$body" "d['summary']['reason']"))"
	a=$(sed -n 's/^DEDI Ann results=//p' "$OUT/Ann.log" | tail -1)
	b=$(sed -n 's/^DEDI Bo results=//p' "$OUT/Bo.log" | tail -1)
	s=$(field "$body" "d['summary']['digest']")
	expect '[[ -n $a && $a == "$b" && $a == "$s" ]]' "one results digest on Ann, Bo and the service ($a / $b / $s)"
	outs=$(field "$body" "'/'.join(sorted(p['outcome'] for p in d['players']))")
	expect '[[ $outs == loss/win ]]' "a win and a loss on record ($outs)"
	notes=$(field "$body" "','.join(n['kind'] for n in d['notes'])")
	expect '[[ $notes == ready,result ]]' "the server's two notes are kept ($notes)"
	r=$(api GET /v1/me "" "$ANN_TOKEN")
	expect '[[ $(field "${r#* }" "d[\"matches\"][0][\"match\"]") == $MATCH ]]' "Ann's own history shows the match"
	keys=$(sqlq sa "$QSJ_SQL_SA_PASSWORD" "SELECT COUNT(*) FROM Matches WHERE Id='$MATCH' AND TicketKey IS NULL AND ReportKey IS NULL" | tr -d '[:space:]')
	expect '[[ $keys == 1 ]]' "the match's keys are gone from the database"
fi

# --- 7: janitor and stop ---
if want 7; then
	echo; echo "== 7. the janitor and an admin stop"
	if [[ -n $MATCH ]]; then
		for _ in $(seq 1 80); do
			[[ "$(docker inspect -f '{{.State.Status}}' qsj-$MATCH 2>/dev/null)" == exited ]] && break
			sleep 0.5
		done
		expect '[[ "$(docker inspect -f "{{.State.Status}}" qsj-$MATCH 2>/dev/null)" == exited ]]' "the server quit by itself after its match"
		"$ROOT/tools/compose.sh" janitor >"$OUT/janitor.log" 2>&1
		expect 'grep -q "Janitor removed qsj-$MATCH" "$OUT/janitor.log"' "the janitor removed it, without the database"
		expect '[[ -z $(docker ps -aq --filter name=qsj-$MATCH) ]]' "no container left"
	fi
	r=$(api POST /v1/admin/servers "{\"accounts\":[\"$ANN\",\"$BO\"]}" "$ADMIN")
	STOP=$(field "${r#* }" "d['match']")
	api DELETE "/v1/admin/servers/$STOP" "" "$ADMIN" >/dev/null
	r=$(api GET "/v1/admin/matches/$STOP" "" "$ADMIN")
	expect '[[ $(field "${r#* }" "d[\"summary\"][\"state\"]") == void && -z $(docker ps -aq --filter name=qsj-$STOP) ]]' "an admin stop voids its match and removes its server"
fi

if [[ "${DOWN:-0}" == 1 ]]; then "$ROOT/tools/compose.sh" down >/dev/null 2>&1; fi
echo
if [[ $fails -eq 0 ]]; then echo "COMPOSE CHECK PASS"; else echo "COMPOSE CHECK FAIL ($fails)"; fi
exit $((fails > 0))
