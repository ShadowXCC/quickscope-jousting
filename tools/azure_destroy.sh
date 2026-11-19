#!/usr/bin/env bash
# Tears an environment down (M25, docs/azure/BUILD.md): its game servers, then everything Terraform
# made for it. The shared root (registry, identities, groups, policy, budget) stays.
#
#   tools/azure_destroy.sh dev
#   CONFIRM=prod tools/azure_destroy.sh prod     prod is refused without it
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=tools/cloud_env.sh
source "$ROOT/tools/cloud_env.sh"
AZ="$ROOT/tools/az.sh"
TF="$ROOT/tools/tf.sh"
D="$ROOT/deploy/terraform"
env="${1:?dev or prod}"
[[ $env == prod && "${CONFIRM:-}" != prod ]] && { echo "prod stays up. CONFIRM=prod to destroy it." >&2; exit 1; }
account=$(sed -n 's/^storage_account_name *= *"\(.*\)"/\1/p' "$D/backend.hcl")

echo "== game servers in rg-qsj-$env-servers"
for group in $("$AZ" container list -g "rg-qsj-$env-servers" --query "[].name" -o tsv); do
	"$AZ" container delete -g "rg-qsj-$env-servers" -n "$group" --yes -o none
	echo "   deleted $group"
done

echo "== $env"
"$TF" -chdir="$D/env" init -input=false -reconfigure -backend-config=../backend.hcl -backend-config="key=env-$env.tfstate" >/dev/null
tag=$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/project.godot")
"$TF" -chdir="$D/env" destroy -input=false ${YES:+-auto-approve} -var-file="$env.tfvars" -var "image_tag=$tag" -var "tfstate_account=$account"
# Application Insights makes a "Failure Anomalies" alert rule of its own, outside Terraform, and it
# outlives the destroy (found at M25). Free, but it is the environment's, so it goes too.
# Its name has spaces ("Failure Anomalies - appi-..."), so read whole lines.
"$AZ" resource list -g "rg-qsj-$env" --resource-type microsoft.alertsmanagement/smartDetectorAlertRules --query "[].id" -o tsv |
	while IFS= read -r rule; do
		[[ -n "$rule" ]] || continue
		"$AZ" resource delete --ids "$rule" -o none
		echo "   deleted ${rule##*/}"
	done
echo "== $env is gone; its resource groups stay, empty (the shared root owns them)"
