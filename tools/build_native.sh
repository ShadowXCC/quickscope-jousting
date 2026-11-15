#!/usr/bin/env bash
# Builds qsj_native (native/). Extra args go to SCons, e.g. target=template_release.
# platform=windows cross-compiles with the LLVM MinGW from tools/setup_native.sh; Linux builds use
# Godot's Linux SDK from the same script, for glibc 2.28.
# Taken from ~/Projects/nOSS/tools/build_native.sh.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ ! -x "$ROOT/.venv/bin/scons" ]]; then
	echo "build_native: no SCons in .venv/ - run tools/setup_native.sh first" >&2
	exit 1
fi
extra=()
if [[ " $* " == *" platform=windows "* ]]; then
	# On PATH rather than as nOSS's mingw_prefix=: godot-cpp pastes the prefix into the compiler
	# command unquoted, and this project's folder name has a space in it. Found by name off PATH,
	# the compiler never appears in a command string at all.
	export PATH="$ROOT/.tools/llvm-mingw/bin:$PATH"
	extra=(use_mingw=yes use_llvm=yes mingw_prefix=)
else
	# Linux: Godot's SDK, GCC 13.2 built against glibc 2.28, so the extension loads wherever Godot
	# does. On PATH the way Godot's own build scripts use it. This machine's g++ made it need this
	# machine's glibc - 2.38 at v0.18.1 - and older distros lost Discord status without a word, so
	# there is deliberately no falling back to it (v0.18.4).
	if [[ ! -x "$ROOT/.tools/linux-sdk/bin/g++" ]]; then
		echo "build_native: no Linux SDK in .tools/ - run tools/setup_native.sh first" >&2
		exit 1
	fi
	export PATH="$ROOT/.tools/linux-sdk/bin:$PATH"
fi
exec "$ROOT/.venv/bin/scons" -C "$ROOT/native" -j"$(nproc)" "${extra[@]}" "$@"
