#!/usr/bin/env bash
# The service's admin CLI (M25): tools/qsj_admin.py, which says what it does (`help`).
#   tools/qsj_admin.sh servers                 # Compose
#   tools/qsj_admin.sh --env prod servers      # Azure, with your `tools/az.sh login`
exec python3 -I "$(dirname "$0")/qsj_admin.py" "$@"
