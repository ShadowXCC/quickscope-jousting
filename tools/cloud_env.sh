# Sourced, not run: the environment every cloud tool runs in (M25). Each tool keeps its config,
# caches and sign-ins inside .tools/ (gitignored) instead of the home folder, the way Godot's
# self-contained mode does (memory: nOSS is the convention reference). The wrappers
# tools/dotnet.sh, tools/az.sh, tools/tf.sh and tools/gh.sh source this, then exec the pinned binary.
#
# Fetched by tools/setup_cloud.sh. Nothing here is installed system-wide.

QSJ_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
QSJ_TOOLS="$QSJ_ROOT/.tools"

# .NET: the SDK, its first-run marker, NuGet's packages and its config.
export DOTNET_ROOT="$QSJ_TOOLS/dotnet"
export DOTNET_CLI_HOME="$QSJ_TOOLS/dotnet-home"
export NUGET_PACKAGES="$QSJ_TOOLS/nuget/packages"
export NUGET_HTTP_CACHE_PATH="$QSJ_TOOLS/nuget/http-cache"
export NUGET_PLUGINS_CACHE_PATH="$QSJ_TOOLS/nuget/plugins-cache"
export DOTNET_CLI_TELEMETRY_OPTOUT=1
export DOTNET_NOLOGO=1
export DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1
export DOTNET_GENERATE_ASPNET_CERTIFICATE=false
export DOTNET_ADD_GLOBAL_TOOLS_TO_PATH=false
# MSBuild leaves worker nodes running for reuse; one build at a time is plenty here.
export MSBUILDDISABLENODEREUSE=1

# Azure CLI: the sign-in, its token cache and config. On a GitHub runner, azure/login has signed the
# runner's own az in at its usual place, and that is the one used (tools/az.sh).
if [[ -z "${GITHUB_ACTIONS:-}" ]]; then
	export AZURE_CONFIG_DIR="$QSJ_TOOLS/azure-config"
fi
export AZURE_CORE_COLLECT_TELEMETRY=false
export AZURE_CORE_ONLY_SHOW_ERRORS=true

# Terraform: no call home (it would write ~/.terraform.d/checkpoint_signature), providers cached once.
export CHECKPOINT_DISABLE=1
export TF_PLUGIN_CACHE_DIR="$QSJ_TOOLS/terraform/plugin-cache"
export TF_IN_AUTOMATION=1

# GitHub CLI: the sign-in and state.
export GH_CONFIG_DIR="$QSJ_TOOLS/gh-config"
export GH_NO_UPDATE_NOTIFIER=1
export GH_PROMPT_DISABLED=1
export XDG_STATE_HOME="$QSJ_TOOLS/xdg-state"
export XDG_DATA_HOME="$QSJ_TOOLS/xdg-data"

# Docker: registry sign-ins (az acr login) go here, not ~/.docker/config.json.
export DOCKER_CONFIG="$QSJ_TOOLS/docker-config"

# Which subscription and tenant Terraform works in: written by tools/azure_bootstrap.sh (gitignored).
if [[ -f "$QSJ_ROOT/deploy/terraform/azure.env" ]]; then
	set -a
	# shellcheck source=/dev/null
	source "$QSJ_ROOT/deploy/terraform/azure.env"
	set +a
fi

export PATH="$DOTNET_ROOT:$QSJ_TOOLS/terraform:$QSJ_TOOLS/gh/bin:$PATH"
# Terraform's azurerm and azapi providers sign in by running `az`: a shim that is tools/az.sh.
if [[ -z "${GITHUB_ACTIONS:-}" ]]; then
	if [[ ! -x "$QSJ_TOOLS/bin/az" ]]; then
		mkdir -p "$QSJ_TOOLS/bin"
		printf '#!/usr/bin/env bash\nexec "%s/tools/az.sh" "$@"\n' "$QSJ_ROOT" >"$QSJ_TOOLS/bin/az"
		chmod +x "$QSJ_TOOLS/bin/az"
	fi
	export PATH="$QSJ_TOOLS/bin:$PATH"
fi
