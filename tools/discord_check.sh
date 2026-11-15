#!/usr/bin/env bash
# v0.13.6 Discord check: the native half of Rich Presence loads, binds and tears down.
#
#   1. the Discord autoload is registered, and stays off on a headless run
#   2. qsj_native is built and registers QsjDiscord
#   3. Discord's library is found in native/bin/, every symbol the presence path
#      calls is bound, and a client is made for this game's application id
#   4. one turn of the SDK's loop answers nothing, and stop() tears it all down
#
# v0.18.4, the Linux floor. Built with this machine's g++, the extension asked for
# glibc 2.38 and did not load on Ubuntu 22.04, Debian 12 or SteamOS 3.4:
#
#   5. each Linux qsj_native asks for no newer glibc than Godot does (2.28)
#   6. it loads under a real glibc 2.28: Godot started by the loader in
#      tools/setup_native.sh's Linux SDK, against that SDK's libraries and none
#      of this machine's, loads the debug build, and the same loader resolves
#      every build, the shipped release one included
#
# A checkout without the build, without Discord's library or without the Linux
# SDK SKIPs what it cannot check rather than failing: all three are optional by
# design (docs/DESIGN.md), and the game runs without them.
#
# It never publishes a status - set_presence is not called - so running it cannot
# put anything on the profile of whoever is logged into Discord here. Whether
# Discord takes a real one is answered by the game's own log line,
# "Discord status: shown", on a windowed run with Discord open.
#
#   tools/discord_check.sh

set -uo pipefail

# Every Godot this check starts, killed however we leave (v0.13.2).
cleanup() { pkill -P $$ >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT"
GLIBC_MAX="2.28" # what Godot 4.7.2's own Linux binary asks for
fail=0
skipped=0

# 1-4.
timeout 120 "$ROOT/tools/godot.sh" --headless -s res://tools/discord_check.gd >"$OUT/discord.log" 2>&1
code=$?
grep -E "^DISCORD" "$OUT/discord.log" | sed 's/^/   /'
if [[ $code -ne 0 ]] || grep -qE "^DISCORD FAIL|SCRIPT ERROR" "$OUT/discord.log"; then
	grep -E "SCRIPT ERROR" "$OUT/discord.log" | head -5 | sed 's/^/   /'
	echo "   (exit $code; see $OUT/discord.log)"
	fail=1
fi
grep -q "^DISCORD SKIP" "$OUT/discord.log" && skipped=1

# 5. The floor.
libs=()
for lib in "$ROOT"/native/bin/libqsj_native.linux.*.so; do
	[[ -f "$lib" ]] && libs+=("$lib")
done
if [[ ${#libs[@]} -eq 0 ]]; then
	echo "   FLOOR SKIP: no Linux qsj_native is built"
	skipped=1
fi
for lib in "${libs[@]}"; do
	if line="$(MAX="$GLIBC_MAX" "$ROOT/tools/glibc_floor.sh" "$lib")"; then
		echo "   FLOOR ok: $(basename "$lib") needs glibc ${line%%  *} (Godot: $GLIBC_MAX)"
	else
		echo "   FLOOR FAIL: $(basename "$lib") needs glibc ${line%%  *}, over Godot's $GLIBC_MAX." \
			"Built with this machine's g++ rather than tools/setup_native.sh's Linux SDK?"
		fail=1
	fi
done
if [[ -f "$ROOT/native/bin/libdiscord_partner_sdk.so" ]]; then
	line="$("$ROOT/tools/glibc_floor.sh" "$ROOT/native/bin/libdiscord_partner_sdk.so")"
	echo "   FLOOR info: Discord's own library needs glibc ${line%%  *}, so status does too"
fi

# 6. A real glibc 2.28.
SYSROOT="$ROOT/.tools/linux-sdk/x86_64-godot-linux-gnu/sysroot"
LOADER="$SYSROOT/lib64/ld-linux-x86-64.so.2"
# The SDK's own libraries and none of this machine's: --inhibit-cache keeps the loader out of
# /etc/ld.so.cache. libpulse finds its common library through an absolute RUNPATH,
# /usr/lib/pulseaudio, which would mean this machine's, so the SDK's copy is named here.
LIBPATH="$SYSROOT/lib64:$SYSROOT/usr/lib64:$SYSROOT/usr/lib/pulseaudio"
godot_bin=""
case "${GODOT:-}" in
"" | */godot.sh) for g in "$ROOT"/.tools/godot/Godot_v*-stable_linux.x86_64; do [[ -x "$g" ]] && godot_bin="$g"; done ;;
*) godot_bin="$GODOT" ;;
esac
if [[ ${#libs[@]} -eq 0 || ! -x "$LOADER" || -z "$godot_bin" ]]; then
	echo "   OLD-GLIBC SKIP: needs a built extension, the Linux SDK (tools/setup_native.sh) and Godot"
	skipped=1
else
	old="$(basename "$(readlink -f "$SYSROOT/usr/lib64/libc.so.6")" .so)" # libc-2.28
	old="glibc ${old#libc-}"
	log="$OUT/discord_${old/ /_}.log"
	# Started by the loader, Godot sees the loader as its executable and misses the ._sc_ beside the
	# real one, so it would make its user folders in ~/.local/share and ~/.config. They go in OUT.
	XDG_DATA_HOME="$OUT/xdg/data" XDG_CONFIG_HOME="$OUT/xdg/config" XDG_CACHE_HOME="$OUT/xdg/cache" \
		timeout 120 "$LOADER" --inhibit-cache --library-path "$LIBPATH" \
		"$godot_bin" --path "$ROOT" --headless -s res://tools/discord_check.gd >"$log" 2>&1
	code=$?
	if grep -q "^DISCORD ok: QsjDiscord is registered" "$log"; then
		echo "   OLD-GLIBC ok: under $old, qsj_native loads and registers QsjDiscord"
		if grep -q "^DISCORD PASS" "$log"; then
			echo "   OLD-GLIBC info: Discord's library loaded there too"
		elif grep -q "^DISCORD SKIP: Discord's library" "$log"; then
			# The game only knows it failed; the loader says why.
			why="$("$LOADER" --inhibit-cache --library-path "$LIBPATH" --list \
				"$ROOT/native/bin/libdiscord_partner_sdk.so" 2>&1 | grep -m1 -oE "[^ /]+: (version .* not found|cannot open .*)")"
			echo "   OLD-GLIBC info: Discord's library does not load there: ${why:-no reason given}"
		fi
		if grep -qE "^DISCORD FAIL|SCRIPT ERROR" "$log"; then
			grep -E "^DISCORD FAIL|SCRIPT ERROR" "$log" | head -5 | sed 's/^/   OLD-GLIBC /'
			fail=1
		fi
	elif grep -q "^DISCORD SKIP: qsj_native is not built" "$log"; then
		echo "   OLD-GLIBC FAIL: under $old, qsj_native does not load (see $log)"
		grep -iE "can't open|cannot open|GLIBC_" "$log" | head -3 | sed 's/^/      /'
		fail=1
	else
		# Not a verdict on the extension: Godot itself never got as far as the check.
		echo "   OLD-GLIBC FAIL: Godot did not run under the SDK's $old (exit $code; see $log)"
		fail=1
	fi
	# Godot above loads the debug build only. The loader alone checks every build, the shipped
	# release one included. It exits 0 even when a version is missing, so its words are read.
	for lib in "${libs[@]}"; do
		why="$("$LOADER" --inhibit-cache --library-path "$LIBPATH" --list "$lib" 2>&1 |
			grep -m1 -oE "(version .* not found|cannot open .*)")"
		if [[ -z "$why" ]]; then
			echo "   OLD-GLIBC ok: the loader resolves $(basename "$lib")"
		else
			echo "   OLD-GLIBC FAIL: the loader rejects $(basename "$lib"): $why"
			fail=1
		fi
	done
fi

if [[ $fail -ne 0 ]]; then
	echo "discord check: FAIL (see $OUT)"
	exit 1
fi
if [[ $skipped -ne 0 ]]; then
	echo "discord check: PASS (skipped some; see above)"
else
	echo "discord check: PASS"
fi
