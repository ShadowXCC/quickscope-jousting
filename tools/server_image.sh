#!/usr/bin/env bash
# Builds the dedicated server's container image (M24): exports the server (tools/export.sh Server)
# and builds deploy/game-server/Dockerfile around it, tagged qsj-server:<version> and :latest.
#
#   tools/server_image.sh               # export, then build
#   NO_EXPORT=1 tools/server_image.sh   # build from the export already in export/server/
#
# Needs Docker (already on this machine; nothing is installed). The image stays local: pushing to a
# registry (Azure Container Registry) is M25's.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/project.godot")"
if [[ "${NO_EXPORT:-0}" != 1 ]]; then
	"$ROOT/tools/export.sh" Server
fi
docker build -q -f "$ROOT/deploy/game-server/Dockerfile" -t "qsj-server:$VERSION" -t qsj-server:latest \
	--label "org.opencontainers.image.version=$VERSION" \
	--label "org.opencontainers.image.title=Quickscope Jousting dedicated server" \
	"$ROOT/export/server" >/dev/null
bytes=$(docker image inspect -f '{{.Size}}' "qsj-server:$VERSION")
echo "== qsj-server:$VERSION ($((bytes / 1048576)) MB)"
