#!/usr/bin/env bash
# M28's done-when: 2v2 online, matchmade from the real menus against the real service on Docker
# Compose, each match ridden on a game server Compose starts for it (docs/DESIGN.md, M28's row).
#
#   1  up: the service and the server images at this build; casual, ranked and the Grand Tourney open
#   2  ranked 2v2: a duo (Ann leads Bo, by a party code) and two solos (Cy asks PRIMARY, Di SECOND).
#      The duo waits 30 s for a duo, then rides the solos. Roles honoured, first to 5, every player
#      reads the same Reckoning, and the 2v2 ladder holds what openskill.py gets replaying the match
#      with teams (tools/openskill_ref.py); the 1v1 ladder is untouched
#   3  casual 2v2: a couch pair (Eve, and a second device) and a lone solo (Gil). The pair waits 30 s
#      for a duo; Gil reads the knight's countdown and rides with a knight second after 60 s. The
#      service holds Eve once, as a pair
#   4  a 2v2 Grand Tourney: a duo (Hal leads Ivy) and a solo (Jo) in one public 2v2 lobby; Jo gets
#      a knight second; ridden to the ceremony, every client printing the same final bracket, and the
#      service holding every person's placing
#
#   tools/team_queue_check.sh                # brings Compose up (rebuilding images at a new build)
#   SECTIONS="1 2" tools/team_queue_check.sh
#   DOWN=1 tools/team_queue_check.sh         # and takes Compose down after
#
# Needs Docker. Nothing here talks to Steam or Azure: Steam is the stand-in (--fake-steam), Container
# Instances is Docker. Each run uses fresh accounts, so ratings start from nothing every time.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="$ROOT/tools/godot.sh"
QSCENE="res://tests/online/queue_check.tscn"
GSCENE="res://tests/online/grand_check.tscn"
SECTIONS="${SECTIONS:-1 2 3 4}"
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

echo "== team queue check: build $BUILD; logs in $OUT"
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
r=$(api POST /v1/admin/dev-token "{\"key\":\"$QSJ_ADMIN_DEV_KEY\"}")
ADMIN=$(field "${r#* }" "d['token']")

BASE=$(( ($(date +%s) % 100000) * 10 ))
steam_of() { python3 -c "print(76561197960265728 + $1)"; }

# client <name> <account> <plan> [args...]: a joust player from Boot, headless, in the background.
client() {
	local name=$1 account=$2 plan=$3; shift 3
	"$GODOT" --headless "$QSCENE" -- "--fake-steam=$account:$name" "--service=$U" "--plan=$plan" "--name=$name" \
		--no-discord --mute --attract=off "--delay=$DELAY" "--jitter=$JITTER" "--loss=$LOSS" \
		"--stats-path=$OUT/$name.stats.json" "--settings-path=$OUT/$name.settings.json" "$@" \
		>"$OUT/$name.log" 2>&1 &
}
# grand <name> <account> [args...]: a Grand Tourney player from Boot.
grand() {
	local name=$1 account=$2; shift 2
	"$GODOT" --headless "$GSCENE" -- "--fake-steam=$account:$name" "--service=$U" "--plan=public" "--name=$name" \
		--no-discord --mute --attract=off "--stats-path=$OUT/$name.stats.json" "--settings-path=$OUT/$name.settings.json" "$@" \
		>"$OUT/$name.log" 2>&1 &
}
done_ok() { grep -q "^$2 $1 done: [0-9]* checks, 0 failures" "$OUT/$1.log"; }
report() {
	local who=$1 tag=${2:-QUEUE}
	if done_ok "$who" "$tag"; then good "$who's run: $(grep -c "^$tag $who ok" "$OUT/$who.log") checks"
	else bad "$who's run (log $OUT/$who.log)"; grep "^$tag $who FAIL" "$OUT/$who.log" | head -5 | sed 's/^/     /'; fi
}
digest_of() { grep -o "^QUEUE $1 results=[0-9a-f]*" "$OUT/$1.log" | tail -1 | sed 's/.*=//'; }
match_of() { sed -n "s/^QUEUE $1 results=.* match=\(m-[0-9a-z-]*\).*/\1/p" "$OUT/$1.log" | tail -1; }
# follow <client> <file>: the client's server's log, followed from its container while it lives.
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
	for q in casual ranked grand; do api PUT /v1/admin/queues/$q '{"open":true,"message":""}' "$ADMIN" >/dev/null; done
	r=$(api GET /v1/status)
	expect '[[ "$(field "${r#* }" "all(d[\"queues\"][q][\"open\"] for q in (\"casual\",\"ranked\",\"grand\"))")" == True ]]' \
		"casual, ranked and the Grand Tourney are open (2v2 rides its mode's switch)"
fi

ANN=$((BASE + 1)); BO=$((BASE + 2)); CY=$((BASE + 3)); DI=$((BASE + 4)); EVE=$((BASE + 5)); GIL=$((BASE + 7))
HAL=$((BASE + 8)); IVY=$((BASE + 9)); JO=$((BASE + 10))

# --- 2: ranked 2v2 ---
if want 2; then
	echo; echo "== 2. ranked 2v2: a duo and two solos, roles, first to 5, the 2v2 ladder, $((DELAY * 2)) ms / $LOSS%"
	PARTY="$OUT/party.txt"; rm -f "$PARTY"
	client Ann $ANN duo-lead --queue=ranked "--code-file=$PARTY" --timeout=1500
	sleep 2
	client Bo $BO duo-join --queue=ranked "--code-file=$PARTY" --timeout=1500
	sleep 2
	client Cy $CY solo2 --queue=ranked --role=primary --timeout=1500
	client Di $DI solo2 --queue=ranked --role=second --timeout=1500
	follow Ann "$OUT/ranked.server.log" &
	wait
	for who in Ann Bo Cy Di; do report $who; done
	a=$(digest_of Ann); b=$(digest_of Bo); c=$(digest_of Cy); d=$(digest_of Di)
	expect '[[ -n $a && "$a" == "$b" && "$a" == "$c" && "$a" == "$d" ]]' "all four read the same Reckoning ($a)"
	m=$(match_of Ann)
	r=$(api GET "/v1/admin/matches/$m" "" "$ADMIN")
	echo "$r" >"$OUT/ranked.match.json"
	summary=$(field "${r#* }" "'%s %s %s' % (d['summary']['team'], d['summary']['wins'], d['summary']['origin'])")
	expect '[[ $summary == "2 5 ranked" ]]' "the service holds a ranked 2v2, first to 5 ($m: $summary)"
	seats=$(field "${r#* }" "' '.join('%s:%s:%s' % (p['persona'], p['side'], p['seat']) for p in d['players'])")
	echo "     seats: $seats"
	expect '[[ "$(field "${r#* }" "{p[\"persona\"]: p[\"seat\"] for p in d[\"players\"]} == {\"Ann\":\"primary\",\"Bo\":\"second\",\"Cy\":\"primary\",\"Di\":\"second\"}")" == True ]]' \
		"roles honoured: the duo as its party said, Cy primary and Di second as they asked"
	expect '[[ "$(field "${r#* }" "len({p[\"side\"] for p in d[\"players\"] if p[\"persona\"] in (\"Ann\",\"Bo\")}) == 1 and len({p[\"side\"] for p in d[\"players\"]}) == 2")" == True ]]' \
		"the duo rides one horse, the solos the other"
	waited=$(grep -o "QUEUE Ann prompt 1" "$OUT/Ann.log" | head -1)
	# The reference: openskill.py rates the same match, with teams, from fresh ratings.
	row=$(field "${r#* }" "__import__('json').dumps({'winner':[p['steam_id'] for p in d['players'] if p['side']==d['summary']['winner']],'loser':[p['steam_id'] for p in d['players'] if p['side']!=d['summary']['winner']],'spared':[p['steam_id'] for p in d['players'] if p['outcome']=='loss' and any(q['outcome']=='left' and q['side']==p['side'] for q in d['players'])]})")
	echo "{\"matches\":[$row]}" >"$OUT/replay2.json"
	want_r=$("$OPENSKILL" -I "$ROOT/tools/openskill_ref.py" --replay "$OUT/replay2.json")
	for acct in $ANN $BO $CY $DI; do
		id=$(steam_of $acct)
		r=$(api GET "/v1/admin/players/$id" "" "$ADMIN")
		got=$(field "${r#* }" "'%.3f %.3f' % (d['ranked_2v2']['mu'], d['ranked_2v2']['sigma'])")
		one=$(field "${r#* }" "d['ranked']")
		ref=$(field "$want_r" "'%.3f %.3f' % (d['$id']['mu'], d['$id']['sigma'])")
		close=$(python3 -c "import sys; a=sys.argv[1].split(); b=sys.argv[2].split(); print(len(a)==2 and len(b)==2 and all(abs(float(x)-float(y))<2e-3 for x,y in zip(a,b)))" "$got" "$ref" 2>/dev/null)
		expect '[[ $close == True && $one == None ]]' "$(field "${r#* }" "d['persona']")'s 2v2 rating is openskill.py's, teams and all: $got (reference $ref); no 1v1 rating"
	done
	for who in Ann Bo Cy Di; do echo "     $who: $(grep -o "rating line: .*" "$OUT/$who.log" | head -1)"; done
fi

# --- 3: casual 2v2: a couch pair, and a knight second ---
if want 3; then
	echo; echo "== 3. casual 2v2: a couch pair, and a lone solo's knight second after 60 s"
	client Eve $EVE couch --queue=casual --timeout=1200
	sleep 2
	client Gil $GIL solo2 --queue=casual --role=either --knight --timeout=1200
	follow Eve "$OUT/casual.server.log" &
	wait
	for who in Eve Gil; do report $who; done
	e=$(digest_of Eve); g=$(digest_of Gil)
	expect '[[ -n $e && "$e" == "$g" ]]' "both read the same Reckoning ($e)"
	expect 'grep -q "^QUEUE Gil knight line: No partner yet. A knight rides second in" "$OUT/Gil.log"' \
		"Gil reads \"$(sed -n 's/^QUEUE Gil knight line: //p' "$OUT/Gil.log" | head -1)\""
	expect 'grep -q "^QUEUE Gil prompt 1: casual 2v2, seat primary, with a knight" "$OUT/Gil.log"' "Gil's prompt: primary, with a knight"
	expect 'grep -q "^QUEUE Eve prompt 1: casual 2v2, seat pair, with " "$OUT/Eve.log"' "Eve's prompt: the couch pair ($(sed -n 's/^QUEUE Eve prompt 1: //p' "$OUT/Eve.log"))"
	m=$(match_of Eve)
	r=$(api GET "/v1/admin/matches/$m" "" "$ADMIN")
	echo "$r" >"$OUT/casual.match.json"
	eve=$(field "${r#* }" "' '.join('%s:%s' % (p['persona'], p['seat']) for p in d['players'])")
	expect '[[ " $eve " == *" Eve:pair "* ]]' "the service holds Eve once, as a pair ($eve)"
	expect '[[ "$(field "${r#* }" "len(d[\"players\"])")" == 2 && "$(field "${r#* }" "d[\"summary\"][\"wins\"]")" == 3 ]]' \
		"two accounts in a 2v2, first to 3"
	expect 'grep -q "\[dedicated\] up: .* 1 knight(s)" "$OUT/casual.server.log"' "the server seated one knight: $(grep -o 'seats: .*' "$OUT/casual.server.log" | head -1)"
fi

# --- 4: a 2v2 Grand Tourney ---
if want 4; then
	echo; echo "== 4. a 2v2 Grand Tourney: a duo and a solo with a knight second"
	GPARTY="$OUT/grand-party.txt"; rm -f "$GPARTY"
	grand Hal $HAL --team=2 --party=lead "--party-file=$GPARTY" --people=3 --timeout=3000
	sleep 2
	grand Ivy $IVY --team=2 --party=join "--party-file=$GPARTY" --people=3 --timeout=3000
	sleep 8
	grand Jo $JO --team=2 --people=3 --timeout=3000
	follow Hal "$OUT/grand.server.log" &
	wait
	for who in Hal Ivy Jo; do report $who GRAND; done
	h=$(sed -n "s/^GRAND Hal final digest=//p" "$OUT/Hal.log" | tail -1)
	i=$(sed -n "s/^GRAND Ivy final digest=//p" "$OUT/Ivy.log" | tail -1)
	j=$(sed -n "s/^GRAND Jo final digest=//p" "$OUT/Jo.log" | tail -1)
	expect '[[ -n $h && "$h" == "$i" && "$h" == "$j" ]]' "all three print the same final bracket ($h)"
	expect 'grep -q "^GRAND Hal team=Hal & Ivy" "$OUT/Hal.log" && grep -q "^GRAND Ivy team=Hal & Ivy" "$OUT/Ivy.log"' "Hal and Ivy ride as one team"
	expect 'grep -q "^GRAND Jo team=Jo$" "$OUT/Jo.log"' "Jo's team is Jo and a knight second"
	for acct in $HAL $IVY $JO; do
		r=$(api GET "/v1/admin/players/$(steam_of $acct)" "" "$ADMIN")
		p=$(field "${r#* }" "[m for m in d['matches'] if m['origin']=='grand'][0]['outcome']")
		expect '[[ $p == placed ]]' "the service holds $(field "${r#* }" "d['persona']")'s placing ($p)"
	done
fi

echo
[[ "${DOWN:-0}" == 1 ]] && "$ROOT/tools/compose.sh" down >/dev/null 2>&1
if [[ $fails == 0 ]]; then echo "== team queue check: PASS (logs in $OUT)"; else echo "== team queue check: $fails FAILED (logs in $OUT)"; fi
exit $(( fails > 0 ))
