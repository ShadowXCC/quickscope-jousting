#!/usr/bin/env bash
# Sets up and builds qsj_native, the one native piece of this game (Discord Rich Presence,
# v0.13.6). Everything is project-local; remove the folders to undo:
#   native/thirdparty/godot-cpp/    godot-cpp 10.0.0-stable (git submodule)
#   .venv/                          SCons 4.11.1 (Python venv)
#   .tools/llvm-mingw/              Windows cross compiler (LLVM MinGW), skipped with NO_WINDOWS=1
#   native/bin/, native/build/      build output, and Discord's library copied in
#
# Discord's library is optional and is copied, never downloaded: it only comes from the
# authenticated Discord Developer Portal, so there is no URL to pin a checksum against. Without
# it the game builds and runs with presence off.
#
# Modelled on ~/Projects/nOSS/tools/setup_export.sh. Re-running is safe; it skips what is there.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOOLS="$ROOT/.tools"
SCONS_VERSION="4.11.1"
LLVM_MINGW_TAG="20261006"
LLVM_MINGW="llvm-mingw-$LLVM_MINGW_TAG-ucrt-ubuntu-22.04-x86_64"
LLVM_MINGW_SHA256="5f9c6ed95b2d4bdb2869a488c5fd5857fbdabcf288a0aa3eb1da43f6a08d8ab4"
DISCORD_SDK_DIR="${DISCORD_SDK_DIR:-$TOOLS/discord_social_sdk}"

# godot-cpp: the C++ bindings, pinned by the submodule commit (10.0.0-stable).
if [[ ! -f "$ROOT/native/thirdparty/godot-cpp/SConstruct" ]]; then
	echo "== godot-cpp submodule"
	git -C "$ROOT" submodule update --init native/thirdparty/godot-cpp
fi

# SCons, in a venv so nothing is installed system-wide.
if [[ ! -x "$ROOT/.venv/bin/scons" ]]; then
	echo "== SCons $SCONS_VERSION in .venv/"
	python3 -m venv "$ROOT/.venv"
	"$ROOT/.venv/bin/pip" install -q "scons==$SCONS_VERSION"
fi

# LLVM MinGW: cross-compiles the Windows .dll.
if [[ "${NO_WINDOWS:-0}" != 1 && ! -x "$TOOLS/llvm-mingw/bin/x86_64-w64-mingw32-clang++" ]]; then
	echo "== LLVM MinGW $LLVM_MINGW_TAG (~618 MB unpacked)"
	WORK="$(mktemp -d)"
	trap 'rm -rf "$WORK"' EXIT
	curl -fL --progress-bar -o "$WORK/$LLVM_MINGW.tar.xz" \
		"https://github.com/mstorsjo/llvm-mingw/releases/download/$LLVM_MINGW_TAG/$LLVM_MINGW.tar.xz"
	echo "$LLVM_MINGW_SHA256  $WORK/$LLVM_MINGW.tar.xz" | sha256sum -c -
	mkdir -p "$TOOLS"
	rm -rf "$TOOLS/llvm-mingw" "$TOOLS/$LLVM_MINGW"
	tar -xJf "$WORK/$LLVM_MINGW.tar.xz" -C "$TOOLS"
	mv "$TOOLS/$LLVM_MINGW" "$TOOLS/llvm-mingw"
fi

# Discord Social SDK: only the two runtime libraries, next to the extension in native/bin/.
mkdir -p "$ROOT/native/bin"
if [[ -d "$DISCORD_SDK_DIR" ]]; then
	copied=()
	for lib in "lib/release/libdiscord_partner_sdk.so" "bin/release/discord_partner_sdk.dll"; do
		if [[ -f "$DISCORD_SDK_DIR/$lib" ]]; then
			cp -f "$DISCORD_SDK_DIR/$lib" "$ROOT/native/bin/"
			copied+=("$(basename "$lib")")
		fi
	done
	if [[ ${#copied[@]} -gt 0 ]]; then
		echo "== Discord SDK: ${copied[*]}"
	else
		echo "== Discord SDK: nothing to copy from $DISCORD_SDK_DIR (wrong layout?)" >&2
	fi
else
	cat >&2 <<-MSG
		== Discord SDK not found, skipping (Rich Presence will be off).
		   To enable it: download the C++ Social SDK from your app's page at
		   https://discord.com/developers/applications -> Discord Social SDK -> Downloads,
		   unzip it so that $DISCORD_SDK_DIR/{include,lib,bin} exists
		   (or point DISCORD_SDK_DIR at it), then run this script again.
	MSG
fi

echo "== building qsj_native"
"$ROOT/tools/build_native.sh"
"$ROOT/tools/build_native.sh" target=template_release
if [[ "${NO_WINDOWS:-0}" != 1 ]]; then
	"$ROOT/tools/build_native.sh" platform=windows target=template_release
fi
echo "== done: $(ls "$ROOT/native/bin" | tr '\n' ' ')"
