#!/usr/bin/env bash
# A test player near Babylon 5 (Sandbox) while the server or the link freezes for
# a moment, as in the 2026-12-27 playtest (issue 100): how far is the player's own
# ship moved, and how far is it from where the server has it, relative to B5?
#
#   GODOT=/path/to/custom/godot tests/lag/stall_run.sh KIND [STALL_SECONDS] [AT] [SECONDS] [TEST PLAYER FLAGS...]
#
# KIND: "server" freezes the server process (a host whose frame stalls),
#   "client" the player's, "link" holds all traffic in lag_proxy.py while both run on.
# STALL_SECONDS: how long (default 0.4). AT: when, in seconds after the client
#   starts, comma separated (default 22,30,38; it launches at about 12).
# SECONDS: the player's run (default 46).
# Env: STALL_LATENCY (one way, ms, default 5), STALL_PORT (default 2290; the proxy
# uses the next one), STALL_LOGS (a directory to keep the logs in).
set -u
: "${GODOT:?set GODOT to the custom engine binary}"
kind=${1:?server, client or link} stall=${2:-0.4} at=${3:-22,30,38} seconds=${4:-46}
latency=${STALL_LATENCY:-5} port=${STALL_PORT:-2290}
cd "$(dirname "$0")/../.."
logs=${STALL_LOGS:-$(mktemp -d)}
mkdir -p "$logs"

holds=()
[ "$kind" = link ] && holds=("$(sed "s/,/:$stall,/g; s/\$/:$stall/" <<< "$at")")
python3 tests/lag/lag_proxy.py $((port + 1)) "$port" "$latency" 0 0 "${holds[@]}" &
proxy=$!
server='' client=''
trap 'kill $proxy $server $client 2>/dev/null' EXIT
"$GODOT" --headless --log-file "$logs/engine/server.log" --path . --server --pause-when-empty=off --no-save --port="$port" --frame-log \
	> "$logs/server.log" 2>&1 &
server=$!
sleep 3
"$GODOT" --headless --log-file "$logs/engine/client.log" --path . --testplayer --port=$((port + 1)) \
	--faction="Babylon 5" --spawn-at="Babylon 5" --launch --frame-log "${@:5}" > "$logs/client.log" 2>&1 &
client=$!
start=$(date +%s.%N)
sleep_until() { sleep "$(awk -v s="$start" -v a="$1" -v n="$(date +%s.%N)" 'BEGIN { d = s + a - n; print (d > 0) ? d : 0 }')"; }
if [ "$kind" != link ]; then
	frozen=${!kind}
	for moment in ${at//,/ }; do
		sleep_until "$moment"
		kill -STOP "$frozen"
		sleep "$stall"
		kill -CONT "$frozen"
	done
fi
sleep_until "$seconds"
kill "$proxy" "$client" "$server" 2>/dev/null
wait "$client" "$server" 2>/dev/null

strip() { sed 's/\x1b\[[0-9;]*m//g'; }
echo "$kind frozen $stall s at $at s, $latency ms one way: ${*:5}. Logs: $logs"
grep -h "Input from\|fell behind" "$logs/server.log" | strip | sed 's/^/  /'
grep -h "Prediction for" "$logs/client.log" | strip | sed 's/^/  /'
python3 tests/lag/frame_compare.py "$logs/server.log" "$logs/client.log" | grep -A6 "Own ship"
echo "Errors (headless client's options-menu errors left out):"
grep -h "ERROR" "$logs/server.log" "$logs/client.log" | grep -v "display server" | strip | sort | uniq -c
