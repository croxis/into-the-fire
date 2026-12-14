#!/usr/bin/env bash
# Into The Fire: dedicated server running the PvP scenario (Ran only, the four wings hostile to each other).
#
# Keep this script next to itf.x86_64 and run it there. Stop the server with Ctrl+C.
#
# Settings are the variables below. Options passed to this script after its name are
# given to the game as well, e.g. ./run_pvp.sh --port=3000 (a later flag wins).
#
#   PORT         UDP port to host on, 1 to 65535. Default 2258. Forward it on your router.
#   GAME_NAME    Name of the hosted game, shown to players.
#   PASSWORD     Password players must enter. Empty means no password.
#                Note: on a shared machine, other users can see it in the process list.
#   MAX_REWIND   How far back, in ms, shots are checked against what the shooter saw
#                (0 to 1000). Default is 250; this script uses a lower value, which suits PvP.
#
# The scenario (--scenario=b5:pvp) sets the starting world. Scenarios are described in
# documentation/scenarios.md.

PORT=2258
GAME_NAME="PvP"
PASSWORD=""
MAX_REWIND=150

cd "$(dirname "$0")" || exit 1
if [[ ! -x ./itf.x86_64 ]]; then
	echo "itf.x86_64 not found next to this script." >&2
	exit 1
fi

args=(--headless --server --scenario=b5:pvp --game="$GAME_NAME" --port="$PORT" --max-rewind="$MAX_REWIND")
if [[ -n "$PASSWORD" ]]; then
	args+=(--password="$PASSWORD")
fi

exec ./itf.x86_64 "${args[@]}" "$@"
