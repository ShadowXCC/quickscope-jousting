#!/usr/bin/env bash
# M25's done-when on Azure itself (docs/azure/BUILD.md, "Prove it works"). Signed in with
# `tools/az.sh login`; the environment deployed (tools/azure_deploy.sh) with its secrets set.
#
#   1  policy: a denied SKU and a denied region are refused before anything is made
#   2  the service answers; the database wakes for it (timed)
#   3  admin: an Entra token for the admin app, with the Admin role, is believed; none is not
#   4  STEAM=1 only: a real Steam login - a Web API ticket from the Steam client here, made for the
#      service's identity - is verified by the live service against Steam's Web API (shows you as
#      "playing Spacewar" for the half minute it takes); with its token, the queue's WebSocket (M26)
#   5  a game server on Container Instances: started for two accounts, ready on its signed note
#      (the cold start timed), its UDP port reached from here by two headless clients who ride a
#      match on the service's tickets over the internet; the result lands in Azure SQL
#   6  the janitor job removes the finished container group
#   7  the database's state and its free-offer settings (SQL_PAUSED=1 expects it paused: run an
#      hour after the last call)
#   8  (M27) a Grand Tourney on Container Instances: an admin test server for two accounts (the
#      queues stay as they are), ridden from here by two headless players to the ceremony over the
#      internet; the placings land in Azure SQL
#   9  (M28) a 2v2 on Container Instances: an admin test server for four accounts, two to a horse,
#      ridden from here by four headless players, each in the chair the orders give them; one
#      digest in Azure SQL
#
#   tools/azure_check.sh [dev|prod]          default prod
#   SECTIONS="1 2 3" tools/azure_check.sh dev
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AZ="$ROOT/tools/az.sh"
TF="$ROOT/tools/tf.sh"
D="$ROOT/deploy/terraform"
GODOT="$ROOT/tools/godot.sh"
ENV="${1:-prod}"
SECTIONS="${SECTIONS:-1 2 3 4 5 6 7 8 9}"
[[ "${STEAM:-0}" == 1 ]] || SECTIONS="${SECTIONS//4/}"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; rm -f "$OUT/ticket"; }
trap cleanup EXIT INT TERM

fails=0
bad() { echo "FAIL $1"; fails=$((fails+1)); }
good() { echo "ok   $1"; }
expect() { if eval "$1"; then good "$2"; else bad "$2"; fi; }
want() { [[ " $SECTIONS " == *" $1 "* ]]; }
field() { python3 -c "import json,sys; d=json.loads(sys.argv[1]); print($2)" "$1" 2>/dev/null; }

"$TF" -chdir="$D/env" init -input=false -reconfigure -backend-config=../backend.hcl -backend-config="key=env-$ENV.tfstate" >/dev/null
"$TF" -chdir="$D/shared" init -input=false -reconfigure -backend-config=../backend.hcl -backend-config=key=shared.tfstate >/dev/null
U=$("$TF" -chdir="$D/env" output -raw service_url)
RG=$("$TF" -chdir="$D/env" output -raw resource_group)
SRG=$("$TF" -chdir="$D/env" output -raw servers_resource_group)
SQL=$("$TF" -chdir="$D/env" output -raw sql_server)
BUILD="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/project.godot")"
echo "== azure check: $ENV at $U; logs in $OUT"

# api <method> <path> [json] [token]: prints "<status> <body>".
api() {
	local args=(-sS -m 150 -o "$OUT/body" -w '%{http_code}' -X "$1" "$U$2" -H 'content-type: application/json')
	[[ -n "${3:-}" ]] && args+=(-d "$3")
	[[ -n "${4:-}" ]] && args+=(-H "authorization: Bearer $4")
	local code; code=$(curl "${args[@]}")
	echo "$code $(cat "$OUT/body")"
}

# --- 1: policy ---
if want 1; then
	echo; echo "== 1. policy refuses before anything is made"
	r=$("$AZ" acr create -n "acrqsjdeny$RANDOM" -g rg-qsj-shared --sku Standard -o none 2>&1)
	expect '[[ $r == *RequestDisallowedByPolicy* ]]' "a Standard registry (Basic only) is refused by policy"
	r=$("$AZ" group create -n rg-qsj-policy-check -l westus2 -o none 2>&1)
	expect '[[ $r == *RequestDisallowedByPolicy* ]]' "a resource group in West US 2 (East US 2 only) is refused by policy"
	r=$("$AZ" storage account create -n "stqsjdeny$RANDOM" -g rg-qsj-shared -l eastus2 --sku Premium_LRS --kind BlockBlobStorage -o none 2>&1)
	expect '[[ $r == *RequestDisallowedByPolicy* ]]' "a Premium storage account (Standard only) is refused by policy"
fi

# --- 2: the service ---
if want 2; then
	echo; echo "== 2. the service"
	expect '[[ "$(curl -fsS -m 120 $U/healthz)" == ok ]]' "it answers /healthz (from zero replicas if it had scaled down)"
	state=$("$AZ" sql db show -g "$RG" -s "$SQL" -n qsj --query status -o tsv)
	t0=$(date +%s.%N)
	r=$(api GET /v1/status)
	t1=$(date +%s.%N)
	expect '[[ ${r%% *} == 200 && $(field "${r#* }" "d[\"build\"]") == $BUILD ]]' "/v1/status reads the database: build $BUILD, in $(python3 -c "print(f'{$t1 - $t0:.1f}')") s (the database was $state)"
fi

# --- 3: admin ---
TOKEN=""
if want 3 || want 5 || want 6 || want 8 || want 9; then
	TOKEN=$("$AZ" account get-access-token --scope "api://qsj-$ENV-admin/admin.api" --query accessToken -o tsv 2>"$OUT/token.err")
fi
if want 3; then
	echo; echo "== 3. admin"
	r=$(api GET /v1/admin/whoami "" "$TOKEN")
	roles=$(field "${r#* }" "','.join(d['roles'])")
	expect '[[ ${r%% *} == 200 && $roles == Admin ]]' "an Entra token for qsj-$ENV-admin holds the Admin role and is believed"
	expect '[[ $(api GET /v1/admin/whoami "" "" | cut -d" " -f1) == 401 ]]' "no token: refused"
	r=$(api POST /v1/admin/dev-token '{"key":"anything"}')
	expect '[[ ${r%% *} == 404 ]]' "the dev admin key does not exist outside Compose"
	r=$(api POST /v1/auth/steam '{"ticket":"fake:76561190000000001:Ann","build":"'"$BUILD"'"}')
	expect '[[ ${r%% *} == 401 ]]' "a stand-in Steam ticket is refused: Steam is real here"
fi

# --- 4: a real Steam login ---
if want 4; then
	echo; echo "== 4. a real Steam login, verified by the live service"
	if ! pgrep -x steam >/dev/null && ! pgrep -f "steamrt64/steam" >/dev/null; then
		bad "Steam is not running here"
	else
		"$GODOT" --headless res://tools/steam_live.tscn -- --steam --no-discord --ticket-only --identity=qsj \
			"--ticket-out=$OUT/ticket" >"$OUT/steam.log" 2>&1 &
		game=$!
		for _ in $(seq 1 150); do [[ -f "$OUT/ticket" ]] && break; kill -0 $game 2>/dev/null || break; sleep 0.2; done
		if [[ -f "$OUT/ticket" ]]; then
			read -r identity hex steam_id <"$OUT/ticket"
			r=$(api POST /v1/auth/steam "{\"ticket\":\"$hex\",\"build\":\"$BUILD\"}")
			rm -f "$OUT/ticket"
			got=$(field "${r#* }" "d['steam_id']")
			persona=$(field "${r#* }" "len(d['persona'])")
			expect '[[ ${r%% *} == 200 && $got == "$steam_id" ]]' "the service verified the ticket with Steam: the right account, and a name ($persona characters)"
			me=$(field "${r#* }" "d['token']")
			r=$(api GET /v1/me "" "$me")
			expect '[[ $(field "${r#* }" "d[\"steam_id\"]") == "$steam_id" ]]' "its token reads that account back from Azure SQL"
			# The queue's WebSocket through Container Apps' ingress (M26), with that token.
			ws=$(python3 "$ROOT/tools/ws_probe.py" "$U" "$me" "$BUILD" 2>&1)
			expect '[[ $ws == *"101"* && $ws == *"\"op\":\"hello\""* ]]' "the queue's WebSocket upgrades through the ingress and says hello"
		else
			bad "no ticket from Steam (see $OUT/steam.log)"
		fi
		wait $game 2>/dev/null
	fi
fi

# --- 5: a game server on Container Instances ---
MATCH=""
if want 5; then
	echo; echo "== 5. a game server on Container Instances, ridden from here"
	ANN=76561190000000001
	BO=76561190000000002
	t0=$(date +%s)
	r=$(api POST /v1/admin/servers "{\"accounts\":[\"$ANN\",\"$BO\"],\"mode\":\"ranked\",\"wins\":1,\"world_seed\":24}" "$TOKEN")
	MATCH=$(field "${r#* }" "d['match']")
	ANN_TICKET=$(field "${r#* }" "d['tickets']['$ANN']")
	BO_TICKET=$(field "${r#* }" "d['tickets']['$BO']")
	expect '[[ ${r%% *} == 200 && $MATCH == m-* ]]' "the service asked Azure for a container group for $MATCH"
	state=""; addr=""
	for _ in $(seq 1 120); do
		r=$(api GET "/v1/admin/matches/$MATCH" "" "$TOKEN")
		state=$(field "${r#* }" "d['summary']['state']")
		[[ $state == ready || $state == failed || $state == void ]] && break
		sleep 3
	done
	addr=$(field "${r#* }" "d['summary']['address']")
	cold=$(( $(date +%s) - t0 ))
	expect '[[ $state == ready && -n $addr ]]' "it said it was ready, signed, at $addr"
	echo "     cold start, request to ready: ${cold} s"
	if [[ $state == ready ]]; then
		# Fresh tickets: the ones from the start may be near their two minutes after a slow cold start.
		r=$(api GET "/v1/admin/servers/$MATCH/tickets" "" "$TOKEN")
		ANN_TICKET=$(field "${r#* }" "d['tickets']['$ANN']")
		BO_TICKET=$(field "${r#* }" "d['tickets']['$BO']")
		HOST=${addr%:*}; SPORT=${addr#*:}
		for who in Ann Bo; do
			tk=$ANN_TICKET; tg=0; [[ $who == Bo ]] && { tk=$BO_TICKET; tg=2; }
			"$GODOT" --headless res://tests/net/dedicated_check.tscn -- "--name=$who" "--ticket=$tk" "--host=$HOST" "--port=$SPORT" \
				--delay=0 --jitter=0 --loss=0 "--stats-path=$OUT/${who}_stats.json" "--settings-path=$OUT/${who}_settings.json" \
				--no-discord --no-steam --mute --expect=complete "--target=$tg" --timeout=300 >"$OUT/$who.log" 2>&1 &
			eval "${who}_pid=$!"
		done
		wait "$Ann_pid"; wait "$Bo_pid"
		for who in Ann Bo; do
			expect 'grep -q "^DEDI ${who^^} PASS" "$OUT/$who.log"' "$who reached the server's UDP port over the internet and rode to the end"
		done
		for _ in $(seq 1 60); do
			r=$(api GET "/v1/admin/matches/$MATCH" "" "$TOKEN")
			state=$(field "${r#* }" "d['summary']['state']")
			[[ $state == concluded || $state == void ]] && break
			sleep 2
		done
		a=$(sed -n 's/^DEDI Ann results=//p' "$OUT/Ann.log" | tail -1)
		s=$(field "${r#* }" "d['summary']['digest']")
		expect '[[ $state == concluded && -n $a && $a == "$s" ]]' "the result is in Azure SQL, one digest with the clients ($a / $s)"
	fi
fi

# --- 6: the janitor ---
if want 6 && [[ -n $MATCH ]]; then
	echo; echo "== 6. the janitor"
	name="qsj-$MATCH"
	for _ in $(seq 1 40); do
		st=$("$AZ" container show -g "$SRG" -n "$name" --query "containers[0].instanceView.currentState.state" -o tsv 2>/dev/null)
		[[ $st == Terminated || -z $st ]] && break
		sleep 3
	done
	expect '[[ $st == Terminated || -z $st ]]' "the server quit by itself after its match ($st)"
	job=$("$TF" -chdir="$D/env" output -raw janitor_job)
	run=$("$AZ" containerapp job start -n "$job" -g "$RG" --query name -o tsv)
	for _ in $(seq 1 60); do
		status=$("$AZ" containerapp job execution show -n "$job" -g "$RG" --job-execution-name "$run" --query properties.status -o tsv 2>/dev/null)
		[[ $status == Succeeded || $status == Failed ]] && break
		sleep 5
	done
	gone=$("$AZ" container show -g "$SRG" -n "$name" --query name -o tsv 2>/dev/null)
	expect '[[ $status == Succeeded && -z $gone ]]' "the janitor job ($run, $status) removed $name"
fi

# --- 7: the database ---
if want 7; then
	echo; echo "== 7. the database"
	db=$("$AZ" sql db show -g "$RG" -s "$SQL" -n qsj -o json)
	echo "     $(field "$db" "f\"status {d['status']}, free offer {d.get('useFreeLimit')}, when spent: {d.get('freeLimitExhaustionBehavior')}, pauses after {d.get('autoPauseDelay')} min, sku {d['currentSku']['name']}\"")"
	expect '[[ $(field "$db" "d.get(\"useFreeLimit\")") == True ]]' "the database is on the free offer"
	if [[ "${SQL_PAUSED:-0}" == 1 ]]; then
		expect '[[ $(field "$db" "d[\"status\"]") == Paused ]]' "it paused while nothing called it"
	fi
fi

# --- 8: a Grand Tourney (M27) ---
if want 8; then
	echo; echo "== 8. a Grand Tourney on Container Instances, ridden from here"
	ANN=76561190000000001
	BO=76561190000000002
	t0=$(date +%s)
	r=$(api POST /v1/admin/servers "{\"accounts\":[\"$ANN\",\"$BO\"],\"mode\":\"grand\",\"grade\":\"fair\",\"names\":[\"Ann\",\"Bo\"]}" "$TOKEN")
	GRAND=$(field "${r#* }" "d['match']")
	expect '[[ ${r%% *} == 200 && $GRAND == m-* ]]' "the service asked Azure for a tourney server, $GRAND"
	state=""
	for _ in $(seq 1 120); do
		r=$(api GET "/v1/admin/matches/$GRAND" "" "$TOKEN")
		state=$(field "${r#* }" "d['summary']['state']")
		[[ $state == ready || $state == failed || $state == void ]] && break
		sleep 3
	done
	addr=$(field "${r#* }" "d['summary']['address']")
	expect '[[ $state == ready && -n $addr ]]' "it said it was ready at $addr after $(( $(date +%s) - t0 )) s"
	if [[ $state == ready ]]; then
		r=$(api GET "/v1/admin/servers/$GRAND/tickets" "" "$TOKEN")
		HOST=${addr%:*}; SPORT=${addr#*:}
		for who in Ann Bo; do
			acct=$ANN; [[ $who == Bo ]] && acct=$BO
			tk=$(field "${r#* }" "d['tickets']['$acct']")
			"$GODOT" --headless res://tests/online/grand_check.tscn -- --plan=ticket "--name=$who" "--ticket=$tk" \
				"--host=$HOST" "--port=$SPORT" --timeout=3000 "--stats-path=$OUT/g${who}_stats.json" \
				"--settings-path=$OUT/g${who}_settings.json" --no-discord --no-steam --mute >"$OUT/grand_$who.log" 2>&1 &
			eval "g${who}_pid=$!"
		done
		wait "$gAnn_pid"; wait "$gBo_pid"
		for who in Ann Bo; do
			expect 'grep -q "^GRAND $who done: [0-9]* checks, 0 failures" "$OUT/grand_$who.log"' "$who rode the tourney to the ceremony over the internet ($(sed -n "s/^GRAND $who placing=//p" "$OUT/grand_$who.log" | tail -1))"
		done
		a=$(sed -n 's/^GRAND Ann final digest=//p' "$OUT/grand_Ann.log" | tail -1)
		b=$(sed -n 's/^GRAND Bo final digest=//p' "$OUT/grand_Bo.log" | tail -1)
		for _ in $(seq 1 60); do
			r=$(api GET "/v1/admin/matches/$GRAND" "" "$TOKEN")
			state=$(field "${r#* }" "d['summary']['state']")
			[[ $state == concluded || $state == void ]] && break
			sleep 2
		done
		s=$(field "${r#* }" "d['summary']['digest']")
		expect '[[ $state == concluded && -n $a && $a == "$b" && $a == "$s" ]]' "the placings are in Azure SQL under the bracket both printed ($a / $b / $s)"
		echo "     placings: $(field "${r#* }" "' '.join('%s/%s' % (p['outcome'], p['placing']) for p in d['players'])")"
	fi
fi

# --- 9: a 2v2 (M28) ---
if want 9; then
	echo; echo "== 9. a 2v2 on Container Instances, four riders from here"
	ACCTS=(76561190000000011 76561190000000012 76561190000000013 76561190000000014)
	NAMES=(Ann Bo Cy Di)
	t0=$(date +%s)
	r=$(api POST /v1/admin/servers "{\"accounts\":[\"${ACCTS[0]}\",\"${ACCTS[1]}\",\"${ACCTS[2]}\",\"${ACCTS[3]}\"],\"mode\":\"casual\",\"team\":2,\"wins\":1,\"world_seed\":28}" "$TOKEN")
	TEAM=$(field "${r#* }" "d['match']")
	expect '[[ ${r%% *} == 200 && $TEAM == m-* ]]' "the service asked Azure for a 2v2 server, $TEAM"
	state=""
	for _ in $(seq 1 120); do
		r=$(api GET "/v1/admin/matches/$TEAM" "" "$TOKEN")
		state=$(field "${r#* }" "d['summary']['state']")
		[[ $state == ready || $state == failed || $state == void ]] && break
		sleep 3
	done
	addr=$(field "${r#* }" "d['summary']['address']")
	expect '[[ $state == ready && -n $addr ]]' "it said it was ready at $addr after $(( $(date +%s) - t0 )) s"
	if [[ $state == ready ]]; then
		r=$(api GET "/v1/admin/servers/$TEAM/tickets" "" "$TOKEN")
		HOST=${addr%:*}; SPORT=${addr#*:}
		pids=()
		for i in 0 1 2 3; do
			tk=$(field "${r#* }" "d['tickets']['${ACCTS[$i]}']")
			"$GODOT" --headless res://tests/net/dedicated_check.tscn -- "--name=${NAMES[$i]}" "--ticket=$tk" "--host=$HOST" "--port=$SPORT" \
				--delay=0 --jitter=0 --loss=0 "--stats-path=$OUT/t${NAMES[$i]}_stats.json" "--settings-path=$OUT/t${NAMES[$i]}_settings.json" \
				--no-discord --no-steam --mute --expect=complete "--target=$i" --timeout=600 >"$OUT/team_${NAMES[$i]}.log" 2>&1 &
			pids+=($!)
		done
		for p in "${pids[@]}"; do wait "$p"; done
		for i in 0 1 2 3; do
			who=${NAMES[$i]}
			expect 'grep -q "^DEDI ${who^^} PASS" "$OUT/team_$who.log"' "$who rode in chair $i ($(sed -n "s/^DEDI $who sits in //p" "$OUT/team_$who.log" | head -1)) to the end"
		done
		for _ in $(seq 1 60); do
			r=$(api GET "/v1/admin/matches/$TEAM" "" "$TOKEN")
			state=$(field "${r#* }" "d['summary']['state']")
			[[ $state == concluded || $state == void ]] && break
			sleep 2
		done
		a=$(sed -n 's/^DEDI Ann results=//p' "$OUT/team_Ann.log" | tail -1)
		d=$(sed -n 's/^DEDI Di results=//p' "$OUT/team_Di.log" | tail -1)
		s=$(field "${r#* }" "d['summary']['digest']")
		expect '[[ $state == concluded && -n $a && $a == "$d" && $a == "$s" ]]' "a 2v2 in Azure SQL, one digest with the clients ($a / $d / $s; team $(field "${r#* }" "d['summary']['team']"))"
	fi
fi

echo
if [[ $fails -eq 0 ]]; then echo "AZURE CHECK PASS"; else echo "AZURE CHECK FAIL ($fails)"; fi
exit $((fails > 0))
