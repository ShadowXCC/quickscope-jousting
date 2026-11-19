#!/usr/bin/env bash
# Runs the pinned az from .tools/ (tools/setup_cloud.sh), with its config kept in .tools/ too
# (tools/cloud_env.sh). Arguments pass straight through.
# shellcheck source=tools/cloud_env.sh
source "$(dirname "$0")/cloud_env.sh"
BIN="$QSJ_TOOLS/azure-cli/bin/az"
if [[ ! -x "$BIN" ]]; then
	echo "az not found. Run tools/setup_cloud.sh first." >&2
	exit 1
fi
exec "$BIN" "$@"
