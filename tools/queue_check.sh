#!/usr/bin/env bash
# M26's done-when: Casual and Ranked Joust, matchmade from the real menus against the real service on
# Docker Compose, each match ridden on a game server Compose starts for it (docs/DESIGN.md, M26's row).
#
#   1  up: the service and the server images at this build; the migration's Ratings table; the
#      casual and ranked queues opened
#   2  casual: Bo declines the first prompt ("Removed from queue."), Ann is put back at the front
#      ("Opponent didn't accept. Back in queue.") and the server started for it is voided; then
#      both accept, ride first to 3 at 80 ms / 5%, press REMATCH, ride leg 2 on the same server,
#      and go back to The Lists. Both see the same results; the service holds both legs
#   3  ranked: Cy in both queues at once (ranked pairs first), Di in ranked; first to 5; a rating
#      line on each Reckoning; REQUEUE lands back on the ranked page, queued again. The service's
#      ratings match openskill.py replaying the same matches (tools/openskill_ref.py)
#   4  a local match interrupted: Ann queues casual, starts a practice match, and the prompt opens
#      over the pause menu; she accepts, leaves the match, and rides Eve on a server
#   5  the admin's view of the queue; a ban kicks a queued player
#   6  (v0.26.1) the Pavilion's Leave button asks first and leaves the server - it once closed only
#      the page - and the other player is told; with the menus' attract joust running, as in a game
#
#   tools/queue_check.sh                     # brings Compose up (rebuilding images at a new build)
#   SECTIONS="1 3" tools/queue_check.sh
#   DOWN=1 tools/queue_check.sh              # and takes Compose down after
#
# Needs Docker. Nothing here talks to Steam or Azure: Steam is the stand-in (--fake-steam), Container
# Instances is Docker. Each run uses fresh accounts, so ratings start from nothing every time.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="$ROOT/tools/godot.sh"
SCENE="res://tests/online/queue_check.tscn"
SECTIONS="${SECTIONS:-1 2 3 4 5 6}"
OUT="${OUT:-$(mktemp -d)}"
DELAY="${DELAY:-40}"
JITTER="${JITTER:-8}"
LOSS="${LOSS:-5}"
U="http://127.0.0.1:${QSJ_SERVICE_PORT:-48080}"
BUILD="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/project.godot")"
OPENSKILL="$ROOT/.tools/openskill-ref/bin/python"
mkdir -p "$OUT"
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM

fails=0
bad() { echo "FAIL $1"; fails=$((fails+1)); }
good() { echo "ok   $1"; }
expect() { if eval "$1"; then good "$2"; else bad "$2"; fi; }
want() { [[ " $SECTIONS " == *" $1 "* ]]; }

echo "== queue check: build $BUILD; logs in $OUT"
running="$(docker inspect -f '{{.Config.Image}}' qsj-service-1 2>/dev/null)"
if [[ "$running" != "qsj-service:$BUILD" || "$(docker inspect -f '{{.State.Health.Status}}' qsj-service-1 2>/dev/null)" != healthy ]]; then
	REBUILD="${REBUILD:-1}" "$ROOT/tools/compose.sh" up >"$OUT/up.log" 2>&1 || { echo "FAIL compose up; see $OUT/up.log"; exit 1; }
fi
set -a; . "$ROOT/deploy/compose/.env"; set +a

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
r=$(api POST /v1/admin/dev-token "{\"key\":\"$QSJ_ADMIN_DEV_KEY\"}")
ADMIN=$(field "${r#* }" "d['token']")

# Fresh accounts every run: the stand-in Steam's account numbers, as SteamIDs.
BASE=$(( ($(date +%s) % 100000) * 10 ))
steam_of() { python3 -c "print(76561197960265728 + $1)"; }

# client <name> <account> <plan> [args...]: a game from Boot, headless, in the background.
client() {
	local name=$1 account=$2 plan=$3; shift 3
	"$GODOT" --headless "$SCENE" -- "--fake-steam=$account:$name" "--service=$U" "--plan=$plan" "--name=$name" \
		--no-discord --mute --attract=off "--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS" \
		"--stats-path=$OUT/$name.stats.json" "--settings-path=$OUT/$name.settings.json" "$@" \
		>"$OUT/$name.$plan.log" 2>&1 &
}
# done_ok <name> <plan>: the driver finished with no failures.
done_ok() { grep -q "^QUEUE $1 done: [0-9]* checks, 0 failures" "$OUT/$1.$2.log"; }
fails_of() { grep "^QUEUE $1 FAIL" "$OUT/$1.$2.log" | head -5 | sed 's/^/     /'; }
digests() { grep -o "^QUEUE $1 results=[0-9a-f]*" "$OUT/$1.$2.log" | sed 's/.*=//' | tr '\n' ' '; }

# --- 1: up ---
if want 1; then
	echo; echo "== 1. up"
	expect '[[ "$(curl -fsS $U/healthz)" == ok ]]' "the service answers"
	expect '[[ "$(docker inspect -f "{{.Config.Image}}" qsj-service-1)" == qsj-service:$BUILD ]]' "the service runs build $BUILD"
	expect 'docker image inspect qsj-server:$BUILD >/dev/null 2>&1' "the game server image is build $BUILD"
	t=$(sqlq qsj_service "$QSJ_SQL_SERVICE_PASSWORD" "SELECT COUNT(*) FROM sys.tables WHERE name = 'Ratings'" | tr -d '[:space:]')
	expect '[[ $t == 1 ]]' "the migration made the Ratings table"
	api PUT /v1/admin/queues/casual '{"open":true,"message":""}' "$ADMIN" >/dev/null
	r=$(api PUT /v1/admin/queues/ranked '{"open":true,"message":""}' "$ADMIN")
	expect '[[ "$(field "${r#* }" "d[\"casual\"][\"open\"] and d[\"ranked\"][\"open\"]")" == True ]]' "casual and ranked are open"
fi

# --- 2: casual ---
ANN=$((BASE + 1)); BO=$((BASE + 2)); CY=$((BASE + 3)); DI=$((BASE + 4)); EVE=$((BASE + 5)); FAY=$((BASE + 6))
GIL=$((BASE + 7)); HAL=$((BASE + 8))
if want 2; then
	echo; echo "== 2. casual: a decline, a ride, a rematch, $((DELAY * 2)) ms / $LOSS%"
	client Ann $ANN casual
	sleep 2
	client Bo $BO casual-decline
	wait
	for who in Ann Bo; do
		plan=casual; [[ $who == Bo ]] && plan=casual-decline
		if done_ok $who $plan; then good "$who's run: $(grep -c "^QUEUE $who ok" "$OUT/$who.$plan.log") checks"; else bad "$who's run (log $OUT/$who.$plan.log)"; fails_of $who $plan; fi
	done
	a=$(digests Ann casual); b=$(digests Bo casual-decline)
	expect '[[ -n $a && "$a" == "$b" ]]' "both read the same two Reckonings ($a)"
	r=$(api GET "/v1/admin/players/$(steam_of $ANN)" "" "$ADMIN")
	legs=$(field "${r#* }" "' '.join(sorted(m['match'] for m in d['matches'] if m['state']=='concluded'))")
	voided=$(field "${r#* }" "sum(1 for m in d['matches'] if m['state']=='void')")
	expect '[[ $(wc -w <<<"$legs") == 2 && $legs == *-2* ]]' "the service holds both legs, concluded ($legs)"
	expect '[[ $voided == 1 ]]' "the server started for the declined prompt was voided"
	m1=$(awk '{print $1}' <<<"$legs")
	r=$(api GET "/v1/admin/matches/$m1" "" "$ADMIN")
	expect '[[ "$(field "${r#* }" "d[\"summary\"][\"wins\"]")" == 3 ]]' "casual is first to 3"
	for _ in $(seq 1 40); do [[ -z $(docker ps -q --filter "name=qsj-$m1") ]] && break; sleep 1; done
	expect '[[ -z $(docker ps -q --filter "name=qsj-$m1") ]]' "the server quit once both had gone"
fi

# --- 3: ranked ---
if want 3; then
	echo; echo "== 3. ranked: both queues at once, first to 5, ratings"
	client Cy $CY ranked --both
	sleep 1
	client Di $DI ranked
	wait
	for who in Cy Di; do
		if done_ok $who ranked; then good "$who's run: $(grep -c "^QUEUE $who ok" "$OUT/$who.ranked.log") checks"; else bad "$who's run (log $OUT/$who.ranked.log)"; fails_of $who ranked; fi
		echo "     $who: $(grep -o "rating line: .*" "$OUT/$who.ranked.log" | head -1)"
	done
	c=$(digests Cy ranked); d=$(digests Di ranked)
	expect '[[ -n $c && "$c" == "$d" ]]' "both read the same Reckoning ($c)"
	# The reference: openskill.py rates the same matches, in the order the service took them.
	r=$(api GET "/v1/admin/players/$(steam_of $CY)" "" "$ADMIN")
	ranked_ids=$(field "${r#* }" "' '.join(m['match'] for m in sorted(d['matches'], key=lambda m: m['ended_at'] or '') if m['origin']=='ranked' and m['state']=='concluded')")
	expect '[[ -n $ranked_ids ]]' "a ranked match on record ($ranked_ids)"
	echo '{"matches":[' >"$OUT/replay.json"; first=1
	for m in $ranked_ids; do
		r=$(api GET "/v1/admin/matches/$m" "" "$ADMIN")
		row=$(field "${r#* }" "__import__('json').dumps({'winner':[p['steam_id'] for p in d['players'] if p['side']==d['summary']['winner']],'loser':[p['steam_id'] for p in d['players'] if p['side']!=d['summary']['winner']]})")
		[[ $first == 1 ]] || echo "," >>"$OUT/replay.json"; first=0
		echo "$row" >>"$OUT/replay.json"
		expect '[[ "$(field "${r#* }" "d[\"summary\"][\"wins\"]")" == 5 ]]' "$m is first to 5"
	done
	echo ']}' >>"$OUT/replay.json"
	want_r=$("$OPENSKILL" -I "$ROOT/tools/openskill_ref.py" --replay "$OUT/replay.json")
	for acct in $CY $DI; do
		id=$(steam_of $acct)
		r=$(api GET "/v1/admin/players/$id" "" "$ADMIN")
		got=$(field "${r#* }" "'%.3f %.3f' % (d['ranked']['mu'], d['ranked']['sigma'])")
		ref=$(field "$want_r" "'%.3f %.3f' % (d['$id']['mu'], d['$id']['sigma'])")
		close=$(python3 -c "import sys; a=sys.argv[1].split(); b=sys.argv[2].split(); print(len(a)==2 and len(b)==2 and all(abs(float(x)-float(y))<2e-3 for x,y in zip(a,b)))" "$got" "$ref" 2>/dev/null)
		expect '[[ $close == True ]]' "$id's rating is openskill.py's: mu, sigma $got (reference $ref)"
	done
fi

# --- 4: a local match interrupted ---
if want 4; then
	echo; echo "== 4. a found match interrupts a local one"
	client Ann $ANN interrupt --queue=casual
	sleep 25
	client Eve $EVE plain --queue=casual
	wait
	for who in Ann Eve; do
		plan=interrupt; [[ $who == Eve ]] && plan=plain
		if done_ok $who $plan; then good "$who's run: $(grep -c "^QUEUE $who ok" "$OUT/$who.$plan.log") checks"; else bad "$who's run (log $OUT/$who.$plan.log)"; fails_of $who $plan; fi
	done
	grep -q "^\[arena\] leaving for a matchmade casual match" "$OUT/Ann.interrupt.log"
	expect '[[ $? == 0 ]]' "Ann left her practice match for the server by its own way out"
fi

# --- 5: the admin's view, and a ban ---
if want 5; then
	echo; echo "== 5. the admin's view of the queue; a ban kicks"
	client Fay $FAY wait --queue=ranked
	for _ in $(seq 1 120); do
		r=$(api GET /v1/admin/waiting "" "$ADMIN")
		[[ "$(field "${r#* }" "len(d['waiting'])")" == 1 ]] && break; sleep 1
	done
	expect '[[ "$(field "${r#* }" "d[\"waiting\"][0][\"persona\"] + \" \" + \",\".join(d[\"waiting\"][0][\"queues\"])")" == "Fay ranked" ]]' "the admin sees Fay waiting for ranked"
	api POST /v1/admin/bans "{\"steam_id\":\"$(steam_of $FAY)\",\"reason\":\"queue check\"}" "$ADMIN" >/dev/null
	wait
	expect 'grep -q "^QUEUE Fay heard-closed: Banned. queue check" "$OUT/Fay.wait.log"' "Fay is told \"Banned. queue check\" and taken out"
	r=$(api GET /v1/admin/waiting "" "$ADMIN")
	expect '[[ "$(field "${r#* }" "len(d[\"waiting\"])")" == 0 ]]' "nobody is left waiting"
	api DELETE "/v1/admin/bans/$(steam_of $FAY)" "" "$ADMIN" >/dev/null
fi

# --- 6: leaving the Pavilion ---
if want 6; then
	echo; echo "== 6. LEAVE in the Pavilion asks, then leaves the server"
	client Gil $GIL pavilion-leave --queue=casual --attract --timeout=200
	sleep 2
	client Hal $HAL stay --queue=casual --attract --timeout=200
	wait
	if done_ok Gil pavilion-leave; then good "Gil's run: $(grep -c "^QUEUE Gil ok" "$OUT/Gil.pavilion-leave.log") checks"; else bad "Gil's run (log $OUT/Gil.pavilion-leave.log)"; fails_of Gil pavilion-leave; fi
	expect 'grep -q "^QUEUE Gil asked: Leave the Pavilion? / Your rider rides on without you." "$OUT/Gil.pavilion-leave.log"' "the Leave button asks \"Leave the Pavilion?\""
	expect '[[ $(grep -c "after leaving, t=.*: boot top=casual" "$OUT/Gil.pavilion-leave.log") -ge 30 ]]' "Gil is on the casual page from then on, not back in the arena"
	expect 'grep -q "chat=Gil dropped. 60 s to return." "$OUT/Hal.stay.log"' "Hal is told Gil dropped"
fi

echo
[[ "${DOWN:-0}" == 1 ]] && "$ROOT/tools/compose.sh" down >/dev/null 2>&1
if [[ $fails == 0 ]]; then echo "== queue check: PASS (logs in $OUT)"; else echo "== queue check: $fails FAILED (logs in $OUT)"; fi
exit $(( fails > 0 ))
