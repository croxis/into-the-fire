#!/usr/bin/env bash
# Saves (#38): a dedicated server stopped by a signal saves its world first. systemd stops a service
# with SIGTERM and a terminal with Ctrl+C sends SIGINT; the godot-custom patch
# 0003-unix-quit-on-sigterm turns both into a clean quit (like closing the window), so WorldSaver's
# _exit_tree save runs. Boot 1 starts a new world and is stopped with SIGTERM, boot 2 must continue it
# and is stopped with SIGINT. While boot 1 runs, a second server on its save must be refused (SaveLock) and
# --dump-save must still read it. Needs godot-custom 4.8-itf.7 or later: stock Godot just dies.
#
# Usage: GODOT=/path/to/godot tests/smoke/save_on_signal_smoke.sh
# Env:   GODOT (default: godot), SMOKE_RUN_SECONDS (default: 5; how long the world runs before the signal)
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$here/../.." && pwd)"
godot="${GODOT:-godot}"
run_seconds="${SMOKE_RUN_SECONDS:-5}"
work="$(mktemp -d)"
known="$here/known_issues.txt"
# shellcheck source=common.sh
. "$here/common.sh"

# Bash starts a script's background jobs with SIGINT ignored, and the engine leaves an inherited ignore alone
# (as it should: a terminal's Ctrl+C must not reach background jobs). With job control on, background jobs
# keep the default, so the server can get SIGINT.
set -m
server=""
trap 'if [ -n "$server" ]; then kill -KILL "$server" 2>/dev/null; fi; rm -rf "$work"' EXIT

# boot LOG SIGNAL READY_LINE [CHECK]: starts the server, waits for READY_LINE in its log, lets the world run, sends
# runs CHECK, sends SIGNAL and waits for the process to end. Fails if it is not ready in 300 s or does not end within 60 s.
boot() {
	local log="$1" sig="$2" ready="$3" waited=0
	# No --quit-after: only the signal may stop it. Started directly (no timeout wrapper), so $! is godot.
	"$godot" --headless --log-file "$work/engine/godot.log" --path "$project" --server --config="$work/server.cfg" --pause-when-empty=off \
		--save-dir="$work/saves" --world=smoke >"$log" 2>&1 &
	server=$!
	until grep -qF "$ready" "$log"; do
		if ! kill -0 "$server" 2>/dev/null; then
			echo "FAIL: the server ended before it was ready"
			return 1
		fi
		if [ "$waited" -ge 300 ]; then
			echo "FAIL: the server was not ready after 300 s"
			return 1
		fi
		sleep 1
		waited=$((waited + 1))
	done
	sleep "$run_seconds"
	if [ -n "${4:-}" ] && ! "$4"; then
		return 1
	fi
	kill -"$sig" "$server"
	waited=0
	while kill -0 "$server" 2>/dev/null; do
		if [ "$waited" -ge 60 ]; then
			echo "FAIL: the server did not end within 60 s of SIG$sig"
			return 1
		fi
		sleep 1
		waited=$((waited + 1))
	done
	wait "$server"
	local status=$?
	server=""
	if [ "$status" -ne 0 ]; then
		echo "FAIL: the server exited with status $status after SIG$sig (killed, not quit?)"
		return 1
	fi
}

# A second server on the running one's save, on another port: it must stop with an error, saying why.
second_server_is_refused() {
	local log="$work/second.log"
	if timeout 120 "$godot" --headless --log-file "$work/engine/godot.log" --path "$project" --server --config="$work/server.cfg" --port=22599 \
			--save-dir="$work/saves" --world=smoke --quit-after 600 >"$log" 2>&1; then
		echo "FAIL: a second server ran the same save"
		return 1
	fi
	if ! grep -qF "is in use" "$log"; then
		echo "FAIL: the second server did not say the save is in use"
		tail -n 30 "$log"
		return 1
	fi
	if ! timeout 120 "$godot" --headless --log-file "$work/engine/godot.log" --path "$project" --dump-save=smoke --save-dir="$work/saves" \
			>"$work/dump.txt" 2>&1 || ! grep -qE '^format [0-9]+' "$work/dump.txt"; then
		echo "FAIL: --dump-save could not read the running world"
		tail -n 30 "$work/dump.txt"
		return 1
	fi
	echo "Save on signal: a second server was refused, --dump-save read the running world"
}

failed=0
check_log() {
	strip_colours "$1"
	local errors
	errors="$(unexpected_errors "$1" "$known")"
	if [ -n "$errors" ]; then
		echo "FAIL: unexpected errors in $(basename "$1"):"
		printf '%s\n' "$errors"
		failed=1
	fi
}

write_server_config "$godot" "$project" "$work/server.cfg" || exit 1
echo "Save on signal: boot 1, new world, stopped with SIGTERM"
boot "$work/boot1.log" TERM "New world, saved to" second_server_is_refused || { tail -n 50 "$work/boot1.log"; exit 1; }
check_log "$work/boot1.log"
saved="$(grep -oE 'Saved .* at tick [0-9]+' "$work/boot1.log" | tail -1)"
if [ -z "$saved" ]; then
	echo "FAIL: boot 1 did not save on SIGTERM"
	tail -n 30 "$work/boot1.log"
	trap - EXIT
	echo "Logs: $work (kept)"
	exit 1
fi
saved_tick="${saved##* }"

echo "Save on signal: boot 2, continuing, stopped with SIGINT"
boot "$work/boot2.log" INT "Continuing " || { tail -n 50 "$work/boot2.log"; exit 1; }
check_log "$work/boot2.log"
continued="$(grep -oE 'Continuing .* from tick [0-9]+' "$work/boot2.log" | tail -1)"
continued_tick="${continued##* }"
saved2="$(grep -oE 'Saved .* at tick [0-9]+' "$work/boot2.log" | tail -1)"
saved2_tick="${saved2##* }"
echo "Save on signal: saved at tick $saved_tick, continued from tick ${continued_tick:-?}, saved again at tick ${saved2_tick:-?}"
if [ "$saved_tick" -le 0 ]; then
	echo "FAIL: boot 1 saved at tick 0: the world never ran"
	failed=1
fi
if [ "${continued_tick:-}" != "$saved_tick" ]; then
	echo "FAIL: boot 2 did not continue from the SIGTERM save"
	failed=1
fi
if [ -z "$saved2" ]; then
	echo "FAIL: boot 2 did not save on SIGINT"
	failed=1
elif [ "$saved2_tick" -le "$saved_tick" ]; then
	echo "FAIL: boot 2's save is not later than boot 1's"
	failed=1
fi

if [ "$failed" -ne 0 ]; then
	echo "Save on signal smoke failed. Logs: $work (kept)"
	trap - EXIT
	exit 1
fi
echo "Save on signal: OK"
