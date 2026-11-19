#!/usr/bin/env bash
# Wires the GitHub repository to Azure (M25, docs/azure/BUILD.md): run after the shared root is
# applied and the repository exists. Signed in with `tools/gh.sh auth login`.
#
#   1. customises the repository's OIDC subject to carry the workflow file, so ci.yml and deploy.yml
#      - both on main - sign in to Azure as different identities
#   2. sets the repository variables the workflows read. Variables, not secrets: none of them
#      opens anything on its own; OIDC is the key.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GH="$ROOT/tools/gh.sh"
TF="$ROOT/tools/tf.sh"
D="$ROOT/deploy/terraform"
repo="${REPO:-ShadowXCC/quickscope-jousting}"

echo "== 1. the OIDC subject for $repo"
"$GH" api -X PUT "repos/$repo/actions/oidc/customization/sub" --input - >/dev/null <<'JSON'
{"use_default": false, "include_claim_keys": ["repo", "context", "job_workflow_ref"]}
JSON
"$GH" api "repos/$repo/actions/oidc/customization/sub"

echo "== 2. repository variables"
"$TF" -chdir="$D/shared" init -input=false -reconfigure -backend-config=../backend.hcl -backend-config=key=shared.tfstate >/dev/null
ids=$("$TF" -chdir="$D/shared" output -json github_identities)
set_var() { "$GH" variable set "$1" --repo "$repo" --body "$2" >/dev/null; echo "   $1"; }
set_var AZURE_TENANT_ID "$("$TF" -chdir="$D/shared" output -raw tenant_id)"
set_var AZURE_SUBSCRIPTION_ID "$("$TF" -chdir="$D/shared" output -raw subscription_id)"
set_var AZURE_CLIENT_ID_CI "$(python3 -c "import json,sys;print(json.loads(sys.argv[1])['ci'])" "$ids")"
set_var AZURE_CLIENT_ID_DEPLOY "$(python3 -c "import json,sys;print(json.loads(sys.argv[1])['deploy'])" "$ids")"
set_var TFSTATE_ACCOUNT "$("$TF" -chdir="$D/shared" output -raw tfstate_account)"
echo "== done"
