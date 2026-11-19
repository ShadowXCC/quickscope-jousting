#!/usr/bin/env bash
# Puts the service's two secrets in its Key Vault (M25, docs/azure/BUILD.md). Never through
# Terraform, so they are in no state file.
#
#   tools/azure_secrets.sh dev|prod              set what is missing
#   ROTATE=token tools/azure_secrets.sh prod      a new token-signing key (every player signs in again)
#
#   Steam--WebApiKey   from .secrets/steam_web_api_key (gitignored; the key M23's proof used)
#   Tokens--SigningKey 32 random bytes, base64url, made here
#
# Values go to az as files, not arguments: an argument shows in `ps`, and a base64url key may begin
# with "-" and be read as an option (M24's finding).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AZ="$ROOT/tools/az.sh"
TF="$ROOT/tools/tf.sh"
D="$ROOT/deploy/terraform"
env="${1:?dev or prod}"
"$TF" -chdir="$D/env" init -input=false -reconfigure -backend-config=../backend.hcl -backend-config="key=env-$env.tfstate" >/dev/null
vault=$("$TF" -chdir="$D/env" output -raw key_vault)
rg=$("$TF" -chdir="$D/env" output -raw resource_group)
tmp=$(mktemp)
chmod 600 "$tmp"
trap 'rm -f "$tmp"' EXIT

has() { "$AZ" keyvault secret show --vault-name "$vault" -n "$1" --query id -o tsv >/dev/null 2>&1; }
put() { "$AZ" keyvault secret set --vault-name "$vault" -n "$1" --file "$tmp" --encoding utf-8 --query name -o tsv >/dev/null; echo "   set $1"; }

echo "== secrets in $vault"
if ! has Steam--WebApiKey || [[ "${ROTATE:-}" == steam ]]; then
	[[ -s "$ROOT/.secrets/steam_web_api_key" ]] || { echo "No .secrets/steam_web_api_key" >&2; exit 1; }
	tr -d '[:space:]' <"$ROOT/.secrets/steam_web_api_key" >"$tmp"
	put Steam--WebApiKey
fi
if ! has Tokens--SigningKey || [[ "${ROTATE:-}" == token ]]; then
	python3 -c "import secrets,base64,sys;sys.stdout.write(base64.urlsafe_b64encode(secrets.token_bytes(32)).rstrip(b'=').decode())" >"$tmp"
	put Tokens--SigningKey
fi
# The service reads them at startup: restart a running revision so it takes new ones.
app=$("$AZ" containerapp list -g "$rg" --query "[0].name" -o tsv)
revision=$("$AZ" containerapp revision list -n "$app" -g "$rg" --query "[?properties.active].name | [0]" -o tsv)
replicas=$("$AZ" containerapp replica list -n "$app" -g "$rg" --revision "$revision" --query "length(@)" -o tsv 2>/dev/null || echo 0)
if [[ "${replicas:-0}" -gt 0 ]]; then
	"$AZ" containerapp revision restart -n "$app" -g "$rg" --revision "$revision" -o none
	echo "   restarted $revision"
fi
echo "== done"
