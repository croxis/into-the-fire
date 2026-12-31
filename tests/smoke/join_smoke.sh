#!/usr/bin/env bash
# Runs a dedicated server and a test player that joins it, picks a faction and
# launches, both headless, then fails if
#  - a step of the join is missing from either log (markers below), or
#  - either process exits early, or
#  - any error is logged that is not listed in the known-issues files.
#
# Unit tests run in one process, with no real connection. This is the test of
# the whole path over ENet: login handshake, interest, spawning on the client,
# snapshots, the ready room's ship picker (its list and the launch it asks
# for, hangars #46), a trade into a stored ship's hold (hangars #49), launch, and the pilot's input reaching the server.
#
# Usage: GODOT=/path/to/godot tests/smoke/join_smoke.sh
# Env:   GODOT (default: godot), JOIN_PORT (default: 2270, so a game on 2258 can keep running),
#        JOIN_TIMEOUT seconds to wait for all markers (default: 90),
#        JOIN_LINGER seconds to keep flying after the last marker (default: 5),
#        JOIN_LOGS directory for server.log and client.log (default: temp dir)
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$here/../.." && pwd)"
godot="${GODOT:-godot}"
port="${JOIN_PORT:-2270}"
deadline_s="${JOIN_TIMEOUT:-90}"
linger="${JOIN_LINGER:-5}"
logs="${JOIN_LOGS:-$(mktemp -d)}"
mkdir -p "$logs"
# Absolute, as CI passes a relative one: Godot makes a relative --log-file's folder under user://, but opens
# the file from the project, and fails.
logs="$(cd "$logs" && pwd)"
server_log="$logs/server.log"
client_log="$logs/client.log"
# shellcheck source=common.sh
. "$here/common.sh"

# Every step of a healthy join, in the order they happen.
server_markers=(
	"Server hosted on port"
	"Nobody is connected: the world is paused"
	"Client Test Player authenticated"
	"A player connected: the world goes on"
	"Created pilot: Test Player in faction Babylon 5"
	"Interest: peer"
	"Hangar choices for Test Player on "
	"Test Player bought 1 "
	"Launching Test Player"
	"First input from Test Player applied"
	"Spawn complete for Test Player"
)
client_markers=(
	"Connection Succeded"
	"factions from server"
	"First snapshot for Auora_Starfury"
	"Hangar choices from "
	"Test player's trade answered: Done"
	"Asking to launch ship "
	"Ship Auora_Starfury faction"
)

server=""
client=""
# Stops PID with SIGTERM, a clean quit with godot-custom 4.8-itf.7 and later, and waits up to 30 s for it
# before killing it.
stop() {
	local pid="$1" waited=0
	[ -n "$pid" ] || return 0
	kill "$pid" 2>/dev/null || return 0
	while kill -0 "$pid" 2>/dev/null && [ "$waited" -lt 60 ]; do
		sleep 0.5
		waited=$((waited + 1))
	done
	kill -KILL "$pid" 2>/dev/null
	wait "$pid" 2>/dev/null
}
# The client first, as a player leaves a running server: a client quitting after its server has gone logs
# a DTLS send error (bio_send) as it says goodbye.
cleanup() {
	stop "$client"
	stop "$server"
}
trap cleanup EXIT

# Prints the markers not yet in LOG. Usage: missing LOG MARKER...
missing() {
	local log="$1"
	shift
	for marker in "$@"; do
		grep -qF "$marker" "$log" || echo "$marker"
	done
}

alive() {
	kill -0 "$1" 2>/dev/null
}

write_server_config "$godot" "$project" "$logs/server.cfg" || exit 1
echo "Join: server and test player on port $port (logs: $logs)"
"$godot" --headless --log-file "$logs/engine/server.log" --path "$project" --server --config="$logs/server.cfg" --port="$port" --save-dir="$logs/saves" >"$server_log" 2>&1 &
server=$!

# Start the client once the server has built its world and paused it, as nobody
# is connected (EmptyPause), however long the boot takes.
start=$SECONDS
until grep -qF "the world is paused" "$server_log"; do
	if ! alive "$server"; then
		echo "FAIL: server exited during boot"
		tail -n 50 "$server_log"
		exit 1
	fi
	if (( SECONDS - start > deadline_s )); then
		echo "FAIL: server not hosting and paused after $deadline_s s"
		exit 1
	fi
	sleep 0.5
done
"$godot" --headless --log-file "$logs/engine/client.log" --path "$project" --testplayer --faction="Babylon 5" --launch --trade \
	--port="$port" >"$client_log" 2>&1 &
client=$!

failed=0
start=$SECONDS
while :; do
	todo="$(missing "$server_log" "${server_markers[@]}"; missing "$client_log" "${client_markers[@]}")"
	[ -z "$todo" ] && break
	for side in server client; do
		pid=${!side}
		if ! alive "$pid"; then
			echo "FAIL: $side exited before the join finished"
			failed=1
		fi
	done
	if [ "$failed" -ne 0 ] || (( SECONDS - start > deadline_s )); then
		[ "$failed" -eq 0 ] && echo "FAIL: join not finished after $deadline_s s"
		echo "Missing markers:"
		printf '%s\n' "$todo" | sed 's/^/  /'
		failed=1
		break
	fi
	sleep 0.5
done

if [ "$failed" -eq 0 ]; then
	echo "Join: done in $((SECONDS - start)) s; flying for $linger s more"
	sleep "$linger"
	for side in server client; do
		if ! alive "${!side}"; then
			echo "FAIL: $side exited after the join"
			failed=1
		fi
	done
fi
cleanup
trap - EXIT
strip_colours "$server_log"
strip_colours "$client_log"

errors="$(unexpected_errors "$server_log" "$here/known_issues.txt")"
if [ -n "$errors" ]; then
	echo "FAIL: unexpected server errors:"
	printf '%s\n' "$errors"
	failed=1
fi
errors="$(unexpected_errors "$client_log" "$here/known_issues.txt" "$here/known_client_issues.txt")"
if [ -n "$errors" ]; then
	echo "FAIL: unexpected client errors:"
	printf '%s\n' "$errors"
	failed=1
fi

if [ "$failed" -ne 0 ]; then
	echo "Join test failed. Logs: $logs"
	exit 1
fi
echo "Join: OK"
