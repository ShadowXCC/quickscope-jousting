#!/usr/bin/env bash
# Runs the pinned Godot from .tools/ (see tools/setup_dev.sh), or $GODOT if set.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Refuse to be told that we are the binary.
#
# Every check script in tools/ sets GODOT to this wrapper's own path, which is
# correct and harmless - until somebody above it exports GODOT. Then:
#
#   $ GODOT=/real/binary bash -c 'GODOT="tools/godot.sh"; declare -p GODOT'
#   declare -x GODOT="tools/godot.sh"
#
# Bash keeps the export attribute across a plain assignment, so the check's own
# GODOT="$ROOT/tools/godot.sh" is handed to this script as an environment
# variable and it execs itself, forever, until the caller's timeout fires. What
# that looks like is four steps of a check failing in a row with empty log files
# and nothing to go on.
#
# [b]The exported value does not have to be wrong.[/b] Exporting GODOT at the
# correct pinned binary is enough - the value that reaches here is whatever the
# check assigned, not what was exported. Running
# `GODOT=/path/to/Godot tools/run_tests.sh` on a machine where .tools/ lives
# elsewhere, which is the obvious correct thing to do from a git worktree, walks
# straight into it. Passing GODOT to a leaf script like shot_check.sh is safe
# only because nothing below a leaf reassigns the name, and that distinction is
# invisible from the call site - hence a guard here rather than a rule to
# remember.
case "${GODOT:-}" in
*/godot.sh) GODOT="" ;;
esac
GODOT="${GODOT:-$ROOT/.tools/godot/Godot_v4.7.2-stable_linux.x86_64}"
if [[ ! -x "$GODOT" ]]; then
	echo "Godot not found. Run tools/setup_dev.sh first." >&2
	exit 1
fi
# A fresh checkout must be imported once before anything will run.
if [[ ! -d "$ROOT/.godot" ]]; then
	"$GODOT" --path "$ROOT" --headless --import >/dev/null 2>&1
fi
exec "$GODOT" --path "$ROOT" "$@"
