#!/usr/bin/env bash
# Runs the pinned dotnet from .tools/ (tools/setup_cloud.sh), with its config kept in .tools/ too
# (tools/cloud_env.sh). Arguments pass straight through.
# shellcheck source=tools/cloud_env.sh
source "$(dirname "$0")/cloud_env.sh"
BIN="$QSJ_TOOLS/dotnet/dotnet"
# .NET keeps a certificate-revocation cache under $HOME/.dotnet/corefx and NuGet a marker under
# ~/.local/share/NuGet, neither of which honours DOTNET_CLI_HOME; a home of its own keeps both in .tools/.
export HOME="$DOTNET_CLI_HOME"
if [[ ! -x "$BIN" ]]; then
	echo "dotnet not found. Run tools/setup_cloud.sh first." >&2
	exit 1
fi
exec "$BIN" "$@"
