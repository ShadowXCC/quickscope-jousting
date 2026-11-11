#!/usr/bin/env bash
# Runs the pinned Godot from .tools/ (see tools/setup_dev.sh), or $GODOT if set.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# Refuse to be told that we are the binary.
#
# Every check script in tools/ sets GODOT to this wrapper's own path, which is
# correct and harmless - until somebody also exports GODOT to find the pinned
# binary, which is what you have to do in a git worktree, where .tools/ does not
# exist. Bash keeps an already-exported name exported when a script assigns to
# it, so the check's GODOT="$ROOT/tools/godot.sh" reaches this script as an
# environment variable and it execs itself, forever, until the caller's timeout
# fires. What that looks like is four steps of a check failing in a row with
# empty log files and nothing to go on.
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
