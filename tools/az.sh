#!/usr/bin/env bash
# Runs the pinned Azure CLI from .tools/ (tools/setup_cloud.sh), with its sign-in and config kept in
# .tools/ too (tools/cloud_env.sh). Arguments pass straight through.
#
# As `python -m azure.cli`, not the venv's `az` launcher: that launcher's shebang is the venv's own
# path, and the space in this project's folder name breaks a shebang.
# shellcheck source=tools/cloud_env.sh
source "$(dirname "$0")/cloud_env.sh"
PY="$QSJ_TOOLS/azure-cli/bin/python"
if [[ ! -x "$PY" && -n "${GITHUB_ACTIONS:-}" ]]; then
	exec az "$@"  # the runner's, signed in by azure/login
fi
if [[ ! -x "$PY" ]]; then
	echo "az not found. Run tools/setup_cloud.sh first." >&2
	exit 1
fi
exec "$PY" -m azure.cli "$@"
