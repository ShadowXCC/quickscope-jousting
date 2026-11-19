#!/usr/bin/env bash
# Runs the online flow on this machine with Docker Compose (M25, deploy/compose/compose.yaml).
#
#   tools/compose.sh up         build the images if missing, start, wait until healthy
#   tools/compose.sh down       stop and delete it all, database included
#   tools/compose.sh janitor    run the janitor once, as Azure's schedule would
#   tools/compose.sh <args>     anything else goes to `docker compose` (logs, ps, exec ...)
#
# Secrets (the SQL passwords, the token key, the dev admin key) are made once into
# deploy/compose/.env, which is gitignored. REBUILD=1 rebuilds the service image first.
# The game server image is tools/server_image.sh's; it is built here only if missing.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIR="$ROOT/deploy/compose"
ENV="$DIR/.env"
VERSION="$(sed -n 's/^config\/version="\(.*\)"/\1/p' "$ROOT/project.godot")"

secret() { python3 -c "import secrets,base64;print(base64.urlsafe_b64encode(secrets.token_bytes(32)).rstrip(b'=').decode())"; }
if [[ ! -f "$ENV" ]]; then
	umask 077
	{
		echo "# Made by tools/compose.sh for the local stand-in only. Never commit."
		# SQL Server wants upper, lower, digit and symbol.
		echo "QSJ_SQL_SA_PASSWORD=Sa1!$(secret)"
		echo "QSJ_SQL_SERVICE_PASSWORD=Svc1!$(secret)"
		echo "QSJ_TOKEN_KEY=$(secret)"
		echo "QSJ_ADMIN_DEV_KEY=$(secret)"
	} >"$ENV"
fi
export QSJ_VERSION="$VERSION"
export QSJ_DOCKER_GID="$(stat -c %g /var/run/docker.sock)"
compose() { docker compose -f "$DIR/compose.yaml" --env-file "$ENV" "$@"; }

case "${1:-up}" in
up)
	if [[ "${REBUILD:-0}" == 1 ]] || ! docker image inspect "qsj-service:$VERSION" >/dev/null 2>&1; then
		echo "== building qsj-service:$VERSION"
		docker build -q -f "$ROOT/deploy/service/Dockerfile" --build-arg "VERSION=$VERSION" \
			-t "qsj-service:$VERSION" -t qsj-service:latest "$ROOT" >/dev/null
	fi
	if ! docker image inspect "qsj-server:$VERSION" >/dev/null 2>&1; then
		echo "== building qsj-server:$VERSION"
		"$ROOT/tools/server_image.sh"
	fi
	compose up -d --wait --quiet-pull
	echo "== up: the service is on http://127.0.0.1:${QSJ_SERVICE_PORT:-48080} (build $VERSION)"
	;;
down)
	# Game servers it started are not Compose's; take them too.
	docker ps -aq --filter label=qsj-app=qsj-server | xargs -r docker rm -f >/dev/null
	compose down -v --remove-orphans
	;;
janitor)
	compose run --rm janitor
	;;
*)
	compose "$@"
	;;
esac
