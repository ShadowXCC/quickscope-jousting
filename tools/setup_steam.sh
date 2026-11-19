#!/usr/bin/env bash
# Fetches GodotSteam, the Steamworks plug-in for Godot (M23), into addons/godotsteam/ - a gitignored
# folder: GodotSteam is neither committed nor built here (docs/DESIGN.md, "Online play").
#
#   GodotSteam GDExtension 4.24 (MIT), with the Steamworks SDK 1.65 redistributables
#   (libsteam_api.so, steam_api64.dll) under Valve's Steamworks SDK Access Agreement.
#
# Only Linux and Windows x86_64 are kept, the two targets this game ships (tools/export.sh), and the
# plug-in's editor updater is left out: nothing here updates itself. The .gdextension is written
# here rather than taken from the zip, naming those two targets only.
#
# Codeberg publishes no checksum for the zip, so the sha256 pinned below is that of the copy first
# downloaded here, on 2026-11-18. Without this folder the game runs with Steam off and Open Field on
# LAN and direct IP only. Re-running is safe; it skips what is there. Remove with:
#   rm -rf addons/godotsteam
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="4.24"
ZIP="godotsteam-$VERSION-gdextension-plugin-4.4.zip"
URL="https://codeberg.org/godotsteam/godotsteam/releases/download/v$VERSION-gde/$ZIP"
SHA256="d4358888959a03f4df0c71aafbcdca8f34b8cb9d4522aa5c8454f0e9e3debbf7"
DEST="$ROOT/addons/godotsteam"
STAMP="$DEST/VERSION"

# What is kept out of the zip, as paths inside addons/godotsteam/.
KEEP=(
	"linux64/libgodotsteam.linux.template_debug.x86_64.so"
	"linux64/libgodotsteam.linux.template_release.x86_64.so"
	"linux64/libsteam_api.so"
	"win64/libgodotsteam.windows.template_debug.x86_64.dll"
	"win64/libgodotsteam.windows.template_release.x86_64.dll"
	"win64/steam_api64.dll"
	"license.md"
)

if [[ -f "$STAMP" && "$(cat "$STAMP")" == "$VERSION $SHA256" ]]; then
	echo "== GodotSteam $VERSION already in addons/godotsteam/"
	exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "== GodotSteam $VERSION GDExtension (~27 MB download, ~19 MB kept)"
curl -fL --progress-bar -o "$WORK/$ZIP" "$URL"
echo "$SHA256  $WORK/$ZIP" | sha256sum -c -

# Unpacked into an empty folder of its own, and only the named files copied out of it.
mkdir "$WORK/unpacked"
unzip -q "$WORK/$ZIP" -d "$WORK/unpacked"
rm -rf "$DEST"
mkdir -p "$DEST"
for f in "${KEEP[@]}"; do
	mkdir -p "$DEST/$(dirname "$f")"
	cp "$WORK/unpacked/addons/godotsteam/$f" "$DEST/$f"
done

cat > "$DEST/godotsteam.gdextension" <<'EOF'
; Written by tools/setup_steam.sh (M23), not GodotSteam's own: the two targets this game ships.
[configuration]
entry_symbol = "godotsteam_init"
compatibility_minimum = "4.4"

[libraries]
linux.debug.x86_64 = "res://addons/godotsteam/linux64/libgodotsteam.linux.template_debug.x86_64.so"
linux.release.x86_64 = "res://addons/godotsteam/linux64/libgodotsteam.linux.template_release.x86_64.so"
windows.debug.x86_64 = "res://addons/godotsteam/win64/libgodotsteam.windows.template_debug.x86_64.dll"
windows.release.x86_64 = "res://addons/godotsteam/win64/libgodotsteam.windows.template_release.x86_64.dll"

[dependencies]
linux.x86_64 = { "res://addons/godotsteam/linux64/libsteam_api.so": "" }
windows.x86_64 = { "res://addons/godotsteam/win64/steam_api64.dll": "" }
EOF

# The game reads the extension list Godot keeps in .godot/, which only a scan of the project
# updates. Without it the folder is there and the game still runs with Steam off.
"$ROOT/tools/godot.sh" --headless --path "$ROOT" --import >/dev/null 2>&1 || true

echo "$VERSION $SHA256" > "$STAMP"
echo "== done: $(cd "$DEST" && find . -type f | sort | tr '\n' ' ')"
