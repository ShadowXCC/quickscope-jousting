#!/usr/bin/env bash
# The one-time start of the Azure build-out (M25, docs/azure/BUILD.md step 3). Run once, signed in
# with `tools/az.sh login`. Safe to run again: it makes only what is missing.
#
#   1. registers the resource providers this build uses (a new subscription has few)
#   2. makes rg-qsj-shared in East US 2
#   3. makes the Terraform state storage: Entra sign-in only (no account keys), versioned, soft delete
#   4. gives you Storage Blob Data Contributor on it (needed once keys are off)
#   5. writes deploy/terraform/backend.hcl (committed: just names) and deploy/terraform/azure.env and
#      shared/budget.auto.tfvars (gitignored: your subscription, tenant and address)
#
# Terraform cannot make the storage its own state lives in, which is why this is a script.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AZ="$ROOT/tools/az.sh"
TF="$ROOT/deploy/terraform"
LOCATION=eastus2
RG=rg-qsj-shared

account=$("$AZ" account show -o json 2>/dev/null) || { echo "Not signed in: tools/az.sh login" >&2; exit 1; }
read -r sub tenant name user <<<"$(python3 -c "import json,sys;a=json.loads(sys.argv[1]);print(a['id'],a['tenantId'],a['name'].replace(' ','_'),a['user']['name'])" "$account")"
echo "== subscription $name ($sub), tenant $tenant, signed in as $user"

echo "== 1. resource providers"
for ns in Microsoft.App Microsoft.ContainerInstance Microsoft.ContainerRegistry Microsoft.Sql Microsoft.KeyVault \
	Microsoft.OperationalInsights Microsoft.Insights Microsoft.ManagedIdentity Microsoft.Storage \
	Microsoft.CostManagement Microsoft.Consumption Microsoft.PolicyInsights Microsoft.AlertsManagement; do
	state=$("$AZ" provider show -n "$ns" --query registrationState -o tsv 2>/dev/null || echo NotRegistered)
	if [[ $state != Registered ]]; then
		"$AZ" provider register -n "$ns" --wait >/dev/null
		echo "   registered $ns"
	fi
done

# Azure SQL keeps trial subscriptions out of busy regions, and says so only when a server is made
# (M25: East US 2 refused). Ask first: the database's region is deploy/terraform/env's sql_location.
SQL_LOCATION="${SQL_LOCATION:-centralus}"
for loc in "$LOCATION" "$SQL_LOCATION"; do
	reason=$("$AZ" rest --method get --url "https://management.azure.com/subscriptions/$sub/providers/Microsoft.Sql/locations/$loc/capabilities?api-version=2023-08-01" \
		--query reason -o tsv 2>/dev/null || true)
	echo "   SQL in $loc: ${reason:-open}"
done

echo "== 2. $RG"
"$AZ" group create -n "$RG" -l "$LOCATION" --tags project=qsj managed_by=bootstrap -o none

echo "== 3. state storage"
acct=$("$AZ" storage account list -g "$RG" --query "[?starts_with(name, 'stqsjtf')].name | [0]" -o tsv)
if [[ -z $acct ]]; then
	acct="stqsjtf$(python3 -c 'import secrets,string;print("".join(secrets.choice(string.ascii_lowercase+string.digits) for _ in range(8)))')"
	"$AZ" storage account create -n "$acct" -g "$RG" -l "$LOCATION" --sku Standard_LRS --kind StorageV2 \
		--min-tls-version TLS1_2 --allow-blob-public-access false --allow-shared-key-access false \
		--https-only true --tags project=qsj managed_by=bootstrap -o none
	echo "   made $acct"
fi
"$AZ" storage account blob-service-properties update -n "$acct" -g "$RG" --enable-versioning true \
	--enable-delete-retention true --delete-retention-days 14 \
	--enable-container-delete-retention true --container-delete-retention-days 14 -o none

echo "== 4. your access to it"
me=$("$AZ" ad signed-in-user show --query id -o tsv)
scope=$("$AZ" storage account show -n "$acct" -g "$RG" --query id -o tsv)
if [[ -z $("$AZ" role assignment list --assignee "$me" --scope "$scope" --role "Storage Blob Data Contributor" --query "[0].id" -o tsv) ]]; then
	"$AZ" role assignment create --assignee-object-id "$me" --assignee-principal-type User \
		--role "Storage Blob Data Contributor" --scope "$scope" -o none
	echo "   granted; it can take a minute or two to apply"
fi
for _ in $(seq 1 30); do
	"$AZ" storage container create -n tfstate --account-name "$acct" --auth-mode login -o none 2>/dev/null && break
	sleep 10
done
"$AZ" storage container show -n tfstate --account-name "$acct" --auth-mode login -o none

echo "== 5. local files"
printf '# Written by tools/azure_bootstrap.sh: where Terraform keeps its state. Names only, no secrets.\nstorage_account_name = "%s"\ncontainer_name       = "tfstate"\n' "$acct" >"$TF/backend.hcl"
umask 077
printf '# Written by tools/azure_bootstrap.sh (gitignored). Read by tools/cloud_env.sh.\nARM_SUBSCRIPTION_ID=%s\nARM_TENANT_ID=%s\n' "$sub" "$tenant" >"$TF/azure.env"
if [[ ! -f "$TF/shared/budget.auto.tfvars" ]]; then
	printf '# Written by tools/azure_bootstrap.sh (gitignored): who gets the budget alerts.\nbudget_emails = ["%s"]\n' "$user" >"$TF/shared/budget.auto.tfvars"
fi
echo "== done: state in $acct/tfstate. Next: tools/azure_deploy.sh shared"
