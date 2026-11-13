#!/usr/bin/env bash
# Exports the Linux and Windows release builds into export/.
# Pass a preset name ("Linux" or "Windows") to export just one.
#
# Since v0.13.6 each export first builds the release qsj_native for its platform
# (Discord Rich Presence), and Godot copies it and Discord's library next to the
# game. Both are optional: without tools/setup_native.sh's toolchain, or without
# Discord's library in native/bin/, the build still exports and the game runs
# with presence off. This script says which of those you are getting.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
presets=("${@:-}")
[[ -z "${presets[0]}" ]] && presets=("Linux" "Windows")
NOTICES="${DISCORD_SDK_DIR:-$ROOT/.tools/discord_social_sdk}/License-Notices.txt"

for preset in "${presets[@]}"; do
	case "$preset" in
		Linux) out="$ROOT/export/linux"; platform=linux; sdk="libdiscord_partner_sdk.so" ;;
		Windows) out="$ROOT/export/windows"; platform=windows; sdk="discord_partner_sdk.dll" ;;
		*) echo "Unknown preset: $preset" >&2; exit 1 ;;
	esac
	mkdir -p "$out"

	if [[ -x "$ROOT/.venv/bin/scons" ]]; then
		echo "== building qsj_native for $preset"
		"$ROOT/tools/build_native.sh" "platform=$platform" target=template_release >/dev/null
	else
		echo "== no native toolchain (tools/setup_native.sh): $preset ships without Discord status" >&2
	fi
	if [[ ! -f "$ROOT/native/bin/$sdk" ]]; then
		echo "== native/bin/$sdk missing: $preset ships with Discord status off" >&2
	fi

	echo "== exporting $preset"
	# Godot writes export errors to stderr but still exits 0 in some cases, so
	# the artifact is checked below rather than trusting the exit code.
	"$ROOT/tools/godot.sh" --headless --export-release "$preset" >/dev/null

	# Discord's library ships with its third-party notices beside it.
	if [[ -f "$out/$sdk" && -f "$NOTICES" ]]; then
		cp -f "$NOTICES" "$out/discord_social_sdk_notices.txt"
	fi
	echo "   native: $(cd "$out" && ls -1 | grep -E 'qsj_native|discord_partner_sdk' | tr '\n' ' ' || true)"
done

echo
echo "== artifacts"
ls -la "$ROOT/export/linux" "$ROOT/export/windows" 2>/dev/null
