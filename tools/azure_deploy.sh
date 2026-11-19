#!/usr/bin/env bash
# Applies the Azure build-out (M25, docs/azure/BUILD.md). The same steps the Deploy workflow runs.
#
#   tools/azure_deploy.sh shared              the shared root: registry, identities, Entra, policy, budget
#   tools/azure_deploy.sh dev|prod [VERSION]  push both images, apply the environment, run the
#                                             migration, smoke-test the service
#
#   PLAN=1   stop after showing the plan          YES=1   apply without asking (CI sets it)
#   VERSION defaults to project.godot's. Images missing locally are built first.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tools/cloud_env.sh
source "$ROOT/tools/cloud_env.sh"
AZ="$ROOT/tools/az.sh"
TF="$ROOT/tools/tf.sh"
D="$ROOT/deploy/terraform"
target="${1:?shared, dev or prod}"
version="${2:-$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/project.godot")}"
version="${version#v}"
[[ -f "$D/backend.hcl" && -f "$D/azure.env" || -n "${CI:-}" ]] || { echo "Run tools/azure_bootstrap.sh first." >&2; exit 1; }
account=$(sed -n 's/^storage_account_name *= *"\(.*\)"/\1/p' "$D/backend.hcl")

init() { "$TF" -chdir="$D/$1" init -input=false -reconfigure -backend-config=../backend.hcl -backend-config="key=$2" >/dev/null; }

# plan <dir> [vars...]: shows the plan, then applies exactly it once agreed.
plan_apply() {
	local dir="$1"; shift
	local planfile="$D/$dir/.terraform/qsj.tfplan"
	"$TF" -chdir="$D/$dir" plan -input=false -out="$planfile" "$@"
	[[ "${PLAN:-0}" == 1 ]] && exit 0
	if [[ "${YES:-0}" != 1 ]]; then
		read -r -p "Apply this plan? [y/N] " answer </dev/tty
		[[ $answer == y || $answer == Y ]] || { echo "Not applied."; exit 1; }
	fi
	"$TF" -chdir="$D/$dir" apply -input=false "$planfile"
}

if [[ $target == shared ]]; then
	echo "== shared root"
	init shared shared.tfstate
	plan_apply shared
	exit 0
fi
[[ $target == dev || $target == prod ]] || { echo "shared, dev or prod" >&2; exit 2; }

echo "== $target at $version"
init shared shared.tfstate
acr=$("$TF" -chdir="$D/shared" output -raw acr_name)
login=$("$TF" -chdir="$D/shared" output -raw acr_login_server)

echo "== 1. images to $login"
if ! docker image inspect "qsj-service:$version" >/dev/null 2>&1; then
	docker build -q -f "$ROOT/deploy/service/Dockerfile" --build-arg "VERSION=$version" -t "qsj-service:$version" "$ROOT" >/dev/null
fi
if ! docker image inspect "qsj-server:$version" >/dev/null 2>&1; then
	"$ROOT/tools/server_image.sh"
fi
"$AZ" acr login -n "$acr" >/dev/null
for image in qsj-service qsj-server; do
	docker tag "$image:$version" "$login/$image:$version"
	docker push -q "$login/$image:$version" >/dev/null
	echo "   pushed $login/$image:$version"
done

echo "== 2. the environment"
init env "env-$target.tfstate"
plan_apply env -var-file="$target.tfvars" -var "image_tag=$version" -var "tfstate_account=$account"

rg=$("$TF" -chdir="$D/env" output -raw resource_group)
url=$("$TF" -chdir="$D/env" output -raw service_url)

# A new environment's service cannot start without its two secrets (it refuses to). Set any that are
# missing; CI cannot (no Key Vault Secrets Officer), and by then they exist.
if [[ -z "${CI:-}" ]]; then
	"$ROOT/tools/azure_secrets.sh" "$target"
	init env "env-$target.tfstate"
fi

echo "== 3. the migration"
job=$("$TF" -chdir="$D/env" output -raw migrate_job)
run=$("$AZ" containerapp job start -n "$job" -g "$rg" --query name -o tsv)
status=""
for _ in $(seq 1 120); do
	status=$("$AZ" containerapp job execution show -n "$job" -g "$rg" --job-execution-name "$run" --query properties.status -o tsv 2>/dev/null || true)
	[[ $status == Succeeded || $status == Failed ]] && break
	sleep 5
done
echo "   $run: $status"
if [[ $status != Succeeded ]]; then
	echo "   The migration did not succeed. Its log (Log Analytics, a minute behind):" >&2
	echo "   tools/az.sh monitor log-analytics query -w \$(tools/tf.sh -chdir=deploy/terraform/env output -raw log_analytics_workspace_id) --analytics-query \"ContainerAppConsoleLogs_CL | where ContainerJobName_s == '$job' | order by TimeGenerated desc | take 50\"" >&2
	exit 1
fi

echo "== 4. smoke test at $url"
for _ in $(seq 1 30); do curl -fsS -m 30 "$url/healthz" >/dev/null 2>&1 && break; sleep 5; done
curl -fsS -m 30 "$url/healthz" >/dev/null && echo "   /healthz ok"
# /v1/status reads the database: the first call after a pause waits for it to wake.
t0=$(date +%s)
status=$(curl -fsS -m 120 "$url/v1/status") && echo "   /v1/status ok after $(( $(date +%s) - t0 )) s: $status"

# The admin page's sign-in must be able to come back to this URL; the shared root sets that.
if [[ -z "${CI:-}" ]]; then
	client=$("$TF" -chdir="$D/shared" output -json admin_apps | python3 -c "import json,sys;print(json.load(sys.stdin)['$target']['client_id'])")
	if ! "$AZ" ad app show --id "$client" --query "spa.redirectUris" -o tsv 2>/dev/null | grep -qx "$url/admin/"; then
		echo "== the admin page's sign-in does not know $url yet: run tools/azure_deploy.sh shared"
	fi
fi
echo "== $target is up: $url"
