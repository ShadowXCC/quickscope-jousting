#!/usr/bin/env bash
# Exports the Linux and Windows release builds into export/.
# Pass a preset name ("Linux" or "Windows") to export just one.
#
# "Server" (M24) exports the dedicated server, export/server/qsj_server.x86_64: the "Linux Server"
# preset, a dedicated_server export with its visuals stripped and neither Steam nor Discord in it.
# It is never exported by default; tools/server_image.sh builds it into the container image.
#
# Since v0.13.6 each export first builds the release qsj_native for its platform
# (Discord Rich Presence), and Godot copies it and Discord's library next to the
# game. Both are optional: without tools/setup_native.sh's toolchain, or without
# Discord's library in native/bin/, the build still exports and the game runs
# with presence off. This script says which of those you are getting. Since v0.18.4 it refuses to
# ship a Linux qsj_native that asks for a newer glibc than Godot itself (2.28).
#
# Since v0.23.0 GodotSteam ships the same way (M23): tools/setup_steam.sh puts it in
# addons/godotsteam/, and Godot copies its library and Steam's beside the game. Without it the build
# exports and Steam is off - Open Field rides LAN & IP only - and this script says so. Steam's own
# license terms ship beside its library.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
presets=("${@:-}")
[[ -z "${presets[0]}" ]] && presets=("Linux" "Windows")
NOTICES="${DISCORD_SDK_DIR:-$ROOT/.tools/discord_social_sdk}/License-Notices.txt"

for preset in "${presets[@]}"; do
	case "$preset" in
		Linux) out="$ROOT/export/linux"; platform=linux; sdk="libdiscord_partner_sdk.so" ;;
		Windows) out="$ROOT/export/windows"; platform=windows; sdk="discord_partner_sdk.dll" ;;
		Server) out="$ROOT/export/server"; platform=server; sdk="" ;;
		*) echo "Unknown preset: $preset" >&2; exit 1 ;;
	esac
	mkdir -p "$out"

	# The dedicated server (M24): no native code at all - no Discord, no Steam - so nothing to build,
	# check or copy. Exported fresh, so a stale library from an older layout cannot linger in it.
	if [[ "$platform" == server ]]; then
		rm -rf "$out" && mkdir -p "$out"
		echo "== exporting the dedicated server"
		"$ROOT/tools/godot.sh" --headless --export-release "Linux Server" >/dev/null
		if [[ ! -x "$out/qsj_server.x86_64" || ! -f "$out/qsj_server.pck" ]]; then
			echo "== the server export failed: no qsj_server.x86_64 and .pck in $out" >&2
			exit 1
		fi
		echo "   server: $(cd "$out" && ls -1 | tr '\n' ' ')($(du -sh "$out" | cut -f1))"
		continue
	fi

	if [[ -x "$ROOT/.venv/bin/scons" ]]; then
		echo "== building qsj_native for $preset"
		"$ROOT/tools/build_native.sh" "platform=$platform" target=template_release >/dev/null
	else
		echo "== no native toolchain (tools/setup_native.sh): $preset ships without Discord status" >&2
	fi
	if [[ ! -f "$ROOT/native/bin/$sdk" ]]; then
		echo "== native/bin/$sdk missing: $preset ships with Discord status off" >&2
	fi
	if [[ ! -f "$ROOT/addons/godotsteam/godotsteam.gdextension" ]]; then
		echo "== addons/godotsteam missing (tools/setup_steam.sh): $preset ships with Steam off" >&2
	fi

	echo "== exporting $preset"
	# Godot writes export errors to stderr but still exits 0 in some cases, so
	# the artifact is checked below rather than trusting the exit code.
	"$ROOT/tools/godot.sh" --headless --export-release "$preset" >/dev/null

	# What ships must load wherever Godot does: no newer glibc than its own 2.28 (v0.18.4).
	if [[ "$platform" == linux ]]; then
		shopt -s nullglob
		shipped=("$out"/libqsj_native.*.so "$out"/libgodotsteam.*.so "$out"/libsteam_api.so)
		shopt -u nullglob
		if [[ ${#shipped[@]} -gt 0 ]] && ! MAX=2.28 "$ROOT/tools/glibc_floor.sh" "${shipped[@]}" >/dev/null; then
			echo "== a native library needs a newer glibc than Godot's 2.28; not shipping it:" >&2
			MAX=2.28 "$ROOT/tools/glibc_floor.sh" "${shipped[@]}" | sed 's/^/   /' >&2
			exit 1
		fi
	fi

	# Discord's library ships with its third-party notices beside it.
	if [[ -f "$out/$sdk" && -f "$NOTICES" ]]; then
		cp -f "$NOTICES" "$out/discord_social_sdk_notices.txt"
	fi
	# GodotSteam's licence, and Valve's terms for steam_api, beside them (ATTRIBUTION.md).
	if [[ -f "$ROOT/addons/godotsteam/license.md" ]] && ls "$out" | grep -qE 'godotsteam'; then
		cp -f "$ROOT/addons/godotsteam/license.md" "$out/godotsteam_license.md"
	fi
	echo "   native: $(cd "$out" && ls -1 | grep -E 'qsj_native|discord_partner_sdk|godotsteam|steam_api' | tr '\n' ' ' || true)"
done

echo
echo "== artifacts"
# Only what exists: a fresh checkout that exported just the server has no linux/ or windows/, and a
# failing ls would fail the export (found by CI at M25).
for dir in "$ROOT/export/linux" "$ROOT/export/windows" "$ROOT/export/server"; do
	if [[ -d "$dir" ]]; then
		ls -la "$dir"
	fi
done
