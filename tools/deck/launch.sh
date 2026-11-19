#!/bin/bash
# Quickscope Jousting on a Steam Deck: the library entry's target (tools/deck_check.sh, v0.18.1).
#
# deck_check copies this beside the exported game as "Quickscope Jousting" and adds it to the
# Deck's library as a non-Steam game, so its runs are launched by Steam into Game Mode - the
# frame a player gets, under gamescope, with the overlay - rather than started from a shell.
#
# Played from the library it is just the game. When deck_check has left an arm in
# perf/next.args (its name, then one argument a line), it runs that arm instead, on settings and
# a record of its own so nothing the player has chosen or earned changes the number, and logs it
# to perf/logs/<name>.log.
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
cd "$HERE" || exit 1
GAME="$HERE/QuickscopeJousting.x86_64"

if [[ ! -f perf/next.args ]]; then
	exec "$GAME" "$@"
fi

mv -f perf/next.args perf/current.args
name="$(head -n 1 perf/current.args)"
mapfile -t args < <(tail -n +2 perf/current.args)
# What the arm wants of the environment: the headroom arms bypass gamescope's WSI layer (arm.sh).
if [[ -f perf/next.env ]]; then
	set -a
	# shellcheck disable=SC1091
	. perf/next.env
	set +a
	rm -f perf/next.env
fi
mkdir -p perf/logs
# Fresh every arm: a profiling run plays a practice match, and a record that grew between arms
# would be a difference between them.
rm -f perf/settings.cfg perf/stats.cfg
# The bare -- is required: an exported binary keeps everything before it for the engine.
"$GAME" -- "${args[@]}" --settings-path="$HERE/perf/settings.cfg" --stats-path="$HERE/perf/stats.cfg" \
	--mute --no-discord --no-steam >"perf/logs/$name.log" 2>&1
code=$?
echo "EXIT $code" >>"perf/logs/$name.log"
rm -f perf/current.args
exit $code
