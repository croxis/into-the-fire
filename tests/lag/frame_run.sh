#!/usr/bin/env bash
# Two players near Babylon 5 in Ran (Sandbox), each watching the other: how far
# from where the server has them do their clients draw the other's ship and
# shots, relative to B5? (Star systems 2c: FrameShift, Shot.drawn_position.)
#
#   GODOT=/path/to/custom/godot tests/lag/frame_run.sh [LATENCY_MS] [SECONDS] [MOVER FLAGS...]
#
# A dedicated server and two test players in Babylon 5, all with --frame-log
# (boot/frame_probe.gd), each player behind its own lag_proxy.py: "Watcher"
# launches from Babylon 5 too (the Hyperion is at Io since 2026-12-22) and
# coasts; "Mover" launches from Babylon 5 with
# MOVER FLAGS (default --fly --fire). tests/lag/frame_compare.py then lines the
# clients' drawn offsets up with the server's by tick. Examples:
#   frame_run.sh 50 60                  pattern and fire beside B5
#   frame_run.sh 50 240 --fly-out       straight out past the 300 km frame edge
#   frame_run.sh 50 300 --jump          through the gate into hyperspace (38 km away)
#
# LATENCY_MS is one way (default 50), SECONDS the players' run (default 60).
# Env: FRAME_PORT (default 2280; the proxies use the next two, which must be free), FRAME_LOGS (a
# directory to keep the logs in; default a temporary one).
set -u
: "${GODOT:?set GODOT to the custom engine binary}"
latency=${1:-50} seconds=${2:-60}
mover_flags=("${@:3}")
[ ${#mover_flags[@]} -eq 0 ] && mover_flags=(--fly --fire)
port=${FRAME_PORT:-2280}
cd "$(dirname "$0")/../.."
logs=${FRAME_LOGS:-$(mktemp -d)}
mkdir -p "$logs"

python3 tests/lag/lag_proxy.py $((port + 1)) "$port" "$latency" 0 0 &
proxy_w=$!
python3 tests/lag/lag_proxy.py $((port + 2)) "$port" "$latency" 0 0 &
proxy_m=$!
server='' watcher=''
trap 'kill $proxy_w $proxy_m $server $watcher 2>/dev/null' EXIT
timeout -k 5 $((seconds + 10)) "$GODOT" --headless --log-file "$logs/engine/server.log" --path . --server --pause-when-empty=off --save-dir="$logs/saves" --port="$port" --frame-log \
	> "$logs/server.log" 2>&1 &
server=$!
sleep 3
timeout -k 5 "$seconds" "$GODOT" --headless --log-file "$logs/engine/watcher.log" --path . --testplayer --port=$((port + 1)) --name=Watcher \
	--faction="Babylon 5" --spawn-at="Babylon 5" --launch --frame-log > "$logs/watcher.log" 2>&1 &
watcher=$!
timeout -k 5 "$seconds" "$GODOT" --headless --log-file "$logs/engine/mover.log" --path . --testplayer --port=$((port + 2)) --name=Mover \
	--faction="Babylon 5" --spawn-at="Babylon 5" --launch --frame-log "${mover_flags[@]}" \
	> "$logs/mover.log" 2>&1
wait $watcher $server

strip() { sed 's/\x1b\[[0-9;]*m//g'; }
echo "Latency $latency ms one way ($seconds s), mover: ${mover_flags[*]}. Logs: $logs"
grep -h "Test player" "$logs/mover.log" | strip | sed 's/^.*Test player/  Mover:/' | head -20
python3 tests/lag/frame_compare.py "$logs/server.log" "$logs/watcher.log" "$logs/mover.log"
echo "Errors (headless clients' options-menu errors left out):"
grep -h "ERROR" "$logs/server.log" "$logs/watcher.log" "$logs/mover.log" | grep -v "display server" \
	| strip | sort | uniq -c
