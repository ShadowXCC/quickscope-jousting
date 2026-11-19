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

# Azure CLI: the sign-in, its token cache and config.
export AZURE_CONFIG_DIR="$QSJ_TOOLS/azure-config"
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

export PATH="$DOTNET_ROOT:$QSJ_TOOLS/terraform:$QSJ_TOOLS/gh/bin:$QSJ_TOOLS/azure-cli/bin:$PATH"
