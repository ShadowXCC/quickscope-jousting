#!/usr/bin/env bash
# Runs the pinned gh from .tools/ (tools/setup_cloud.sh), with its config kept in .tools/ too
# (tools/cloud_env.sh). Arguments pass straight through.
# shellcheck source=tools/cloud_env.sh
source "$(dirname "$0")/cloud_env.sh"
BIN="$QSJ_TOOLS/gh/bin/gh"
if [[ ! -x "$BIN" && -n "${GITHUB_ACTIONS:-}" ]]; then
	exec gh "$@"  # the runner's (hashicorp/setup-terraform, or preinstalled gh)
fi
if [[ ! -x "$BIN" ]]; then
	echo "gh not found. Run tools/setup_cloud.sh first." >&2
	exit 1
fi
exec "$BIN" "$@"
