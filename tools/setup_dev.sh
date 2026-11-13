#!/usr/bin/env bash
# Bootstraps a fresh checkout: pins Godot and the Linux + Windows export
# templates inside .tools/ (gitignored), verified against the official
# SHA512 sums. Nothing is installed system-wide.
# Then builds the native extension with tools/setup_native.sh (NO_NATIVE=1 skips it).
#
# Re-running is safe; it skips what is already in place.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="4.7.2-stable"
TEMPLATE_DIR_VERSION="4.7.2.stable"
BASE="https://github.com/godotengine/godot/releases/download/$VERSION"
GODOT_ZIP="Godot_v${VERSION}_linux.x86_64.zip"
GODOT_BIN="Godot_v${VERSION}_linux.x86_64"
TEMPLATES_TPZ="Godot_v${VERSION}_export_templates.tpz"

# Only the templates this project actually exports for; the full .tpz is 1.2 GB.
TEMPLATES=(
	linux_debug.x86_64 linux_release.x86_64
	windows_debug_x86_64.exe windows_release_x86_64.exe
	windows_debug_x86_64_console.exe windows_release_x86_64_console.exe
)

TOOLS="$ROOT/.tools/godot"
TEMPLATE_DEST="$TOOLS/editor_data/export_templates/$TEMPLATE_DIR_VERSION"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$TOOLS" "$TEMPLATE_DEST"

verify() {
	# $1 = filename as it appears in SHA512-SUMS.txt
	local want got
	want="$(grep -E "  \./$1\$|  $1\$" "$WORK/SHA512-SUMS.txt" | awk '{print $1}')"
	if [[ -z "$want" ]]; then
		echo "No published checksum for $1" >&2
		return 1
	fi
	got="$(sha512sum "$WORK/$1" | awk '{print $1}')"
	if [[ "$want" != "$got" ]]; then
		echo "Checksum mismatch for $1" >&2
		return 1
	fi
	echo "   checksum ok: $1"
}

need_editor=1
[[ -x "$TOOLS/$GODOT_BIN" ]] && need_editor=0

need_templates=0
for t in "${TEMPLATES[@]}"; do
	[[ -f "$TEMPLATE_DEST/$t" ]] || need_templates=1
done

if [[ $need_editor -eq 0 && $need_templates -eq 0 ]]; then
	echo "Godot $VERSION and its export templates are already in .tools/"
	exit 0
fi

echo "== fetching published checksums"
curl -fsSL -o "$WORK/SHA512-SUMS.txt" "$BASE/SHA512-SUMS.txt"

if [[ $need_editor -eq 1 ]]; then
	echo "== fetching Godot $VERSION (~74 MB)"
	curl -fsSL -o "$WORK/$GODOT_ZIP" "$BASE/$GODOT_ZIP"
	verify "$GODOT_ZIP"
	unzip -q -o "$WORK/$GODOT_ZIP" -d "$TOOLS/"
	chmod +x "$TOOLS/$GODOT_BIN"
	# Self-contained mode: editor settings and caches stay in .tools/, so this
	# never writes to ~/.config/godot or ~/.local/share/godot.
	touch "$TOOLS/._sc_"
	echo "   installed $TOOLS/$GODOT_BIN"
fi

if [[ $need_templates -eq 1 ]]; then
	echo "== fetching export templates (~1.2 GB download, ~344 MB kept)"
	curl -fsSL -o "$WORK/$TEMPLATES_TPZ" "$BASE/$TEMPLATES_TPZ"
	verify "$TEMPLATES_TPZ"
	paths=(templates/version.txt)
	for t in "${TEMPLATES[@]}"; do paths+=("templates/$t"); done
	( cd "$TEMPLATE_DEST" && unzip -q -j -o "$WORK/$TEMPLATES_TPZ" "${paths[@]}" )
	echo "   installed $(ls -1 "$TEMPLATE_DEST" | wc -l) files in $TEMPLATE_DEST"
fi

# The native extension (Discord Rich Presence). Optional: the game runs without it.
if [[ "${NO_NATIVE:-0}" != 1 ]]; then
	"$ROOT/tools/setup_native.sh"
fi

echo
echo "== done. Import once, then run:"
echo "   tools/godot.sh --headless --import"
echo "   tools/godot.sh"
