#!/usr/bin/env bash
# M27's done-when: the GRAND TOURNEY, from the real menus against the real service on Docker Compose,
# each tourney ridden on a game server Compose starts for it (docs/DESIGN.md, M27's row).
#
#   1  up: the service and the server images at this build; the migration's Placing column; the
#      Grand Tourney's switch opened
#   2  seeding: people seeded apart over 1,000 draws for each count from 2 to 8 (tests/sim/grand_test.gd)
#   3  public: Ann, Bo, Cy and Di find one public lobby; Cy never readies and is removed 60 s after
#      the rest ("Removed: not ready in time."); the other three ride it. Bo vanishes in his first
#      match and a knight takes his place 60 s later; Ann and Di ride it to the ceremony. Every
#      client prints the same bracket digest as the server, the draw shown over the menus while the
#      server started is the server's, and the placings are posted: the service holds each, and the
#      online record counts the tourney
#   4  private: Eve opens a lobby, sets its rules (a Village Fair with a third-place match), and Fay
#      joins it by its code; both ride it to the ceremony, under those rules
#
#   tools/grand_check.sh                     # brings Compose up (rebuilding images at a new build)
#   SECTIONS="1 4" tools/grand_check.sh
#   DOWN=1 tools/grand_check.sh              # and takes Compose down after
#
# Needs Docker. Nothing here talks to Steam or Azure: Steam is the stand-in (--fake-steam), Container
# Instances is Docker. A tourney on Azure itself is tools/azure_check.sh's section 8. Each run uses
# fresh accounts.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="$ROOT/tools/godot.sh"
SCENE="res://tests/online/grand_check.tscn"
SECTIONS="${SECTIONS:-1 2 3 4}"
OUT="${OUT:-$(mktemp -d)}"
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

echo "== grand check: build $BUILD; logs in $OUT"
if want 1 || want 3 || want 4; then
	running="$(docker inspect -f '{{.Config.Image}}' qsj-service-1 2>/dev/null)"
	if [[ "$running" != "qsj-service:$BUILD" || "$(docker inspect -f '{{.State.Health.Status}}' qsj-service-1 2>/dev/null)" != healthy ]]; then
		REBUILD="${REBUILD:-1}" "$ROOT/tools/compose.sh" up >"$OUT/up.log" 2>&1 || { echo "FAIL compose up; see $OUT/up.log"; exit 1; }
	fi
	set -a; . "$ROOT/deploy/compose/.env"; set +a
fi

api() {
	local args=(-sS -o "$OUT/body" -w '%{http_code}' -X "$1" "$U$2" -H 'content-type: application/json')
	[[ -n "${3:-}" ]] && args+=(-d "$3")
	[[ -n "${4:-}" ]] && args+=(-H "authorization: Bearer $4")
	local code; code=$(curl "${args[@]}")
	echo "$code $(cat "$OUT/body")"
}
field() { python3 -c "import json,sys; d=json.loads(sys.argv[1]); print($2)" "$1" 2>/dev/null; }
sqlq() {
	docker exec qsj-sql-1 /opt/mssql-tools18/bin/sqlcmd -C -S localhost -d qsj -U "$1" -P "$2" -h -1 -W -b -Q "SET NOCOUNT ON; $3" 2>&1
}
ADMIN=""
if want 1 || want 3 || want 4; then
	r=$(api POST /v1/admin/dev-token "{\"key\":\"$QSJ_ADMIN_DEV_KEY\"}")
	ADMIN=$(field "${r#* }" "d['token']")
fi

BASE=$(( ($(date +%s) % 100000) * 10 ))
steam_of() { python3 -c "print(76561197960265728 + $1)"; }

# client <name> <account> <plan> [args...]: a game from Boot, headless, in the background.
client() {
	local name=$1 account=$2 plan=$3; shift 3
	"$GODOT" --headless "$SCENE" -- "--fake-steam=$account:$name" "--service=$U" "--plan=$plan" "--name=$name" \
		--no-discord --mute --attract=off "--stats-path=$OUT/$name.stats.json" "--settings-path=$OUT/$name.settings.json" "$@" \
		>"$OUT/$name.log" 2>&1 &
	eval "PID_$name=$!"
}
done_ok() { grep -q "^GRAND $1 done: [0-9]* checks, 0 failures" "$OUT/$1.log"; }
fails_of() { grep "^GRAND $1 FAIL" "$OUT/$1.log" | head -5 | sed 's/^/     /'; }
report() {
	if done_ok "$1"; then good "$1's run: $(grep -c "^GRAND $1 ok" "$OUT/$1.log") checks"; else bad "$1's run (log $OUT/$1.log)"; fails_of "$1"; fi
}
final_of() { sed -n "s/^GRAND $1 final digest=//p" "$OUT/$1.log" | tail -1; }
# follow <client> <file>: the client's server's log, followed from its container while it lives (the
# sweep removes it after): its match id is the one the client's ticket names.
follow() {
	local who="$1" file="$2" m=""
	for _ in $(seq 1 1200); do
		m=$(sed -n 's/.*\[boot\] matchmade join: match \(m-[0-9a-z]*\).*/\1/p' "$OUT/$who.log" 2>/dev/null | head -1)
		[[ -n $m ]] && break
		sleep 1
	done
	[[ -n $m ]] && docker logs -f "qsj-$m" >"$file" 2>&1
}

# --- 1: up ---
if want 1; then
	echo; echo "== 1. up"
	expect '[[ "$(curl -fsS $U/healthz)" == ok ]]' "the service answers"
	expect '[[ "$(docker inspect -f "{{.Config.Image}}" qsj-service-1)" == qsj-service:$BUILD ]]' "the service runs build $BUILD"
	expect 'docker image inspect qsj-server:$BUILD >/dev/null 2>&1' "the game server image is build $BUILD"
	t=$(sqlq qsj_service "$QSJ_SQL_SERVICE_PASSWORD" "SELECT COUNT(*) FROM sys.columns WHERE name = 'Placing' AND object_id = OBJECT_ID('MatchPlayers')" | tr -d '[:space:]')
	expect '[[ $t == 1 ]]' "the migration added MatchPlayers.Placing"
	r=$(api PUT /v1/admin/queues/grand '{"open":true,"message":""}' "$ADMIN")
	expect '[[ "$(field "${r#* }" "d[\"grand\"][\"open\"]")" == True ]]' "the Grand Tourney is open"
fi

# --- 2: seeding ---
if want 2; then
	echo; echo "== 2. people seeded apart over 1,000 draws a count"
	"$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:1 res://addons/gdUnit4/bin/GdUnitCmdTool.gd \
		-a res://tests/sim/grand_test.gd --ignoreHeadlessMode -rd res://reports >"$OUT/seeding.log" 2>&1
	line=$(sed 's/\x1b\[[0-9;]*m//g' "$OUT/seeding.log" | grep -oE "test_people_are_seeded_apart_in_every_draw.*(PASSED|FAILED).*" | head -1)
	expect '[[ $line == *PASSED* ]]' "every pair of people meets no sooner than the bracket allows, 2 to 8 people (${line##* })"
	expect 'grep -q "0 failures" "$OUT/seeding.log"' "the Grand Tourney's data tests ($(grep -o "[0-9]* test cases" "$OUT/seeding.log" | head -1))"
fi

ANN=$((BASE + 1)); BO=$((BASE + 2)); CY=$((BASE + 3)); DI=$((BASE + 4)); EVE=$((BASE + 5)); FAY=$((BASE + 6))

# --- 3 and 4 ride at once: two tourneys on two servers ---
if want 3; then
	# Ann, Bo and Di ready once all four are in, so Cy is in the lobby when they do.
	client Ann $ANN public --people=4 --timeout=2400
	sleep 2
	client Bo $BO public --people=4 --vanish-at=1 --timeout=2400
	sleep 2
	client Cy $CY idle --timeout=400
	sleep 2
	client Di $DI public --people=4 --timeout=2400
	follow Ann "$OUT/public.server.log" &
fi
if want 4; then
	CODE="$OUT/code.txt"; rm -f "$CODE"
	client Eve $EVE open "--code-file=$CODE" '--rules={"grade":"fair","third":true}' --people=2 --timeout=2400
	sleep 3
	client Fay $FAY join "--code-file=$CODE" --timeout=2400
	follow Eve "$OUT/private.server.log" &
fi

if want 3; then
	echo; echo "== 3. public: the unready removed, a dropout's place taken, one bracket everywhere, placings posted"
	wait "$PID_Cy" 2>/dev/null
	report Cy
	expect 'grep -q "^GRAND Cy removed: Removed: not ready in time." "$OUT/Cy.log"' "Cy is removed 60 s after the rest readied"
	wait "$PID_Ann" 2>/dev/null; wait "$PID_Di" 2>/dev/null; wait "$PID_Bo" 2>/dev/null
	report Ann
	report Di
	expect 'grep -q "^GRAND Bo vanishes" "$OUT/Bo.log"' "Bo vanished in his first match"
	m=$(grep -o "riding the Grand Tourney at" "$OUT/Ann.log" >/dev/null && sed -n 's/.*\[boot\] matchmade join: match \(m-[0-9a-z]*\).*/\1/p' "$OUT/Ann.log" | head -1)
	expect '[[ -n $m ]]' "Ann rode on a server of the service's ($m)"
	sleep 3
	expect 'grep -q "\[grand\] .* rides for $(steam_of $BO)" "$OUT/public.server.log"' "a knight took Bo's place on the server"
	expect 'grep -q "Bo dropped. 60 s to return." "$OUT/Ann.log" && grep -q "A knight rides for Bo." "$OUT/Ann.log"' "Ann was told Bo dropped, then that a knight rides for him"
	sd=$(sed -n 's/^\[grand\] over · .*digest \([0-9a-f]*\)$/\1/p' "$OUT/public.server.log" | tail -1)
	a=$(final_of Ann); d=$(final_of Di)
	expect '[[ -n $sd && $a == "$sd" && $d == "$sd" ]]' "Ann and Di print the server's final bracket digest ($a / $d / $sd)"
	dr=$(sed -n 's/^GRAND Ann draw=\([0-9a-f]*\).*/\1/p' "$OUT/Ann.log"); s0=$(sed -n 's/^\[grand\] [^·]*·.*· digest \([0-9a-f]*\)$/\1/p' "$OUT/public.server.log" | head -1)
	expect '[[ -n $dr && $dr == "$s0" ]]' "the draw shown over the menus is the one the server drew ($dr / $s0)"
	# Every digest a client printed is one the server published: nobody's mirror went its own way.
	for who in Ann Di; do
		odd=$(grep -o "^GRAND $who digest=[0-9a-f]*" "$OUT/$who.log" | sed 's/.*=//' | sort -u | while read -r x; do grep -q "digest $x" "$OUT/public.server.log" || echo "$x"; done)
		expect '[[ -z $odd ]]' "every bracket $who saw is one the server published"
	done
	for _ in $(seq 1 60); do
		r=$(api GET "/v1/admin/matches/$m" "" "$ADMIN")
		[[ "$(field "${r#* }" "d['summary']['state']")" == concluded ]] && break; sleep 2
	done
	expect '[[ "$(field "${r#* }" "d[\"summary\"][\"state\"]")" == concluded ]]' "the service took the tourney's report"
	placings=$(field "${r#* }" "' '.join('%s=%s/%s' % (p['persona'] or p['steam_id'][-4:], p['outcome'], p['placing']) for p in d['players'])")
	echo "     placings: $placings"
	expect '[[ "$(field "${r#* }" "all(p[\"placing\"] for p in d[\"players\"])")" == True ]]' "every person has a placing"
	expect '[[ "$(field "${r#* }" "[p[\"outcome\"] for p in d[\"players\"] if p[\"steam_id\"]==\"$(steam_of $BO)\"][0]")" == left ]]' "Bo's is marked left"
	ap=$(sed -n 's/^GRAND Ann placing=//p' "$OUT/Ann.log" | tail -1)
	echo "     Ann's own placing: $ap"
	r=$(api GET "/v1/admin/players/$(steam_of $ANN)" "" "$ADMIN")
	expect '[[ -n "${r#* }" ]]' "the service holds Ann"
	expect 'grep -q "^GRAND Ann spoils: .*Grand Tourneys: 1 entered" "$OUT/Ann.log"' "Ann's own record counts it: 1 entered"
fi

if want 4; then
	echo; echo "== 4. private: a lobby by code, its leader's rules"
	wait "$PID_Eve" 2>/dev/null; wait "$PID_Fay" 2>/dev/null
	report Eve
	report Fay
	expect 'grep -q "^GRAND Fay ok   a private lobby, joined by its code" "$OUT/Fay.log"' "Fay joined Eve's private lobby by its code"
	sleep 3
	expect 'grep -q "Village Fair" "$OUT/private.server.log"' "the server rode it as a Village Fair, the leader's grade"
	expect 'grep -q "^\[grand\] rules .*\"third\":true" "$OUT/private.server.log"' "with its third-place match"
	sd=$(sed -n 's/^\[grand\] over · .*digest \([0-9a-f]*\)$/\1/p' "$OUT/private.server.log" | tail -1)
	e=$(final_of Eve); f=$(final_of Fay)
	expect '[[ -n $sd && $e == "$sd" && $f == "$sd" ]]' "Eve and Fay print the server's final digest ($e / $f / $sd)"
fi

echo
[[ "${DOWN:-0}" == 1 ]] && "$ROOT/tools/compose.sh" down >/dev/null 2>&1
if [[ $fails == 0 ]]; then echo "== grand check: PASS (logs in $OUT)"; else echo "== grand check: $fails FAILED (logs in $OUT)"; fi
exit $(( fails > 0 ))
