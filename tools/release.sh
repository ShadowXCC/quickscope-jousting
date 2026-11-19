#!/usr/bin/env bash
# A release (M25, decided at Start M25: built here, uploaded by script). The game's Linux and
# Windows builds are exported on this machine - the same bytes the checks ran, Discord included,
# which CI cannot build - zipped, and put on a GitHub Release for the version's tag.
#
#   tools/release.sh            export and zip into export/release/, and say what would be published
#   tools/release.sh --publish  also tag vX.Y.Z (if not yet), push the tag, and create the Release
#
# The version is project.godot's; the notes are its section of Changes.md. A tag deploys nothing:
# prod is deployed by running the Deploy workflow for that tag (docs/azure/BUILD.md).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GH="$ROOT/tools/gh.sh"
version="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/project.godot")"
tag="v$version"
out="$ROOT/export/release"
publish=0
[[ "${1:-}" == --publish ]] && publish=1

if [[ -n "$(git -C "$ROOT" status --porcelain --untracked-files=no)" ]]; then
	echo "Uncommitted changes: a release is built from a commit." >&2
	exit 1
fi

echo "== exporting $version"
"$ROOT/tools/export.sh" Linux Windows
rm -rf "$out" && mkdir -p "$out"
(cd "$ROOT/export/linux" && zip -qr "$out/quickscope-jousting-$version-linux-x86_64.zip" .)
(cd "$ROOT/export/windows" && zip -qr "$out/quickscope-jousting-$version-windows-x86_64.zip" .)
# The notes: this version's section of the changelog.
awk -v v="$version" '/^## /{p = index($0, "## " v " ") == 1} p' "$ROOT/Changes.md" >"$out/notes.md"
[[ -s "$out/notes.md" ]] || { echo "No section for $version in Changes.md" >&2; exit 1; }
(cd "$out" && sha256sum ./*.zip >SHA256SUMS)
ls -lh "$out"

if [[ $publish == 0 ]]; then
	echo "== built; tools/release.sh --publish tags $tag and creates its GitHub Release"
	exit 0
fi
if ! git -C "$ROOT" rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
	git -C "$ROOT" tag -a "$tag" -m "Quickscope Jousting $version"
fi
git -C "$ROOT" push origin "$tag"
"$GH" release create "$tag" --title "Quickscope Jousting $version" --notes-file "$out/notes.md" \
	"$out"/*.zip "$out/SHA256SUMS"
echo "== released $tag. To deploy it: tools/gh.sh workflow run deploy.yml -f env=prod -f version=$tag"
