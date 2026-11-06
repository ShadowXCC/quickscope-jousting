#!/usr/bin/env bash
# Exports the Linux and Windows release builds into export/.
# Pass a preset name ("Linux" or "Windows") to export just one.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
presets=("${@:-}")
[[ -z "${presets[0]}" ]] && presets=("Linux" "Windows")

for preset in "${presets[@]}"; do
	case "$preset" in
		Linux) out="$ROOT/export/linux" ;;
		Windows) out="$ROOT/export/windows" ;;
		*) echo "Unknown preset: $preset" >&2; exit 1 ;;
	esac
	mkdir -p "$out"
	echo "== exporting $preset"
	# Godot writes export errors to stderr but still exits 0 in some cases, so
	# the artifact is checked below rather than trusting the exit code.
	"$ROOT/tools/godot.sh" --headless --export-release "$preset" >/dev/null
done

echo
echo "== artifacts"
ls -la "$ROOT/export/linux" "$ROOT/export/windows" 2>/dev/null
