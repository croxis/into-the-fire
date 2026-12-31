#!/usr/bin/env bash
# Saves (#38): boots the dedicated server twice on one save dir. The first boot
# starts a new world and saves it as it quits (--quit-after: a clean shutdown);
# the second must continue it: the same factions and objects, a later game tick.
# Logins surviving a restart are tested in tests/unit/test_world_continue.gd.
#
# Usage: GODOT=/path/to/godot tests/smoke/save_restart_smoke.sh
# Env:   GODOT (default: godot), SMOKE_FRAMES (default: 600)
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$here/../.." && pwd)"
godot="${GODOT:-godot}"
frames="${SMOKE_FRAMES:-600}"
work="$(mktemp -d)"
known="$here/known_issues.txt"
# shellcheck source=common.sh
. "$here/common.sh"
trap 'rm -rf "$work"' EXIT

boot() {
	timeout 600 "$godot" --headless --log-file "$work/engine/godot.log" --path "$project" --quit-after "$frames" --server --config="$work/server.cfg" --pause-when-empty=off \
		--save-dir="$work/saves" --world=smoke --ledger-days=30 >"$1" 2>&1
}

write_server_config "$godot" "$project" "$work/server.cfg" || exit 1
failed=0
for run in 1 2; do
	echo "Save restart: boot $run of 2 ($frames frames)"
	if ! boot "$work/boot$run.log"; then
		echo "FAIL: boot $run exited with an error"
		tail -n 50 "$work/boot$run.log"
		exit 1
	fi
	strip_colours "$work/boot$run.log"
	errors="$(unexpected_errors "$work/boot$run.log" "$known")"
	if [ -n "$errors" ]; then
		echo "FAIL: unexpected errors in boot $run:"
		printf '%s\n' "$errors"
		failed=1
	fi
done

saved="$(grep -oE 'Saved .* at tick [0-9]+' "$work/boot1.log" | tail -1)"
continued="$(grep -oE 'Continuing .* from tick [0-9]+ : [0-9]+ factions' "$work/boot2.log" | tail -1)"
grep -qF "New world, saved to" "$work/boot1.log" || { echo "FAIL: boot 1 did not start a new world"; failed=1; }
if [ -z "$saved" ]; then
	echo "FAIL: boot 1 did not save as it quit"
	failed=1
elif [ -z "$continued" ]; then
	echo "FAIL: boot 2 did not continue the saved world"
	failed=1
else
	saved_tick="${saved##* }"
	continued_tick="$(sed -E 's/.*from tick ([0-9]+) :.*/\1/' <<<"$continued")"
	factions="$(sed -E 's/.* : ([0-9]+) factions/\1/' <<<"$continued")"
	echo "Save restart: saved at tick $saved_tick, continued from tick $continued_tick with $factions factions"
	if [ "$saved_tick" -le 0 ] || [ "$continued_tick" -ne "$saved_tick" ]; then
		echo "FAIL: the game time did not go on from the save"
		failed=1
	fi
	if [ "$factions" -le 0 ]; then
		echo "FAIL: no factions came back"
		failed=1
	fi
fi
# Objects (#39): boot 2 builds as many from the save as boot 1 saved.
saved_objects="$(grep -oE 'Saved .* at tick [0-9]+ *: *[0-9]+ objects' "$work/boot1.log" | tail -1 | grep -oE '[0-9]+ objects' | grep -oE '[0-9]+')"
loaded_objects="$(grep -oE 'players, *-?[0-9]+ objects' "$work/boot2.log" | tail -1 | grep -oE -- '-?[0-9]+ objects' | grep -oE -- '-?[0-9]+')"
echo "Save restart: saved ${saved_objects:-?} objects, continued with ${loaded_objects:-?}"
if [ -z "$saved_objects" ] || [ "$saved_objects" -le 0 ] || [ "$saved_objects" != "$loaded_objects" ]; then
	echo "FAIL: the saved objects did not come back"
	failed=1
fi
grep -qF "Saved " "$work/boot2.log" || { echo "FAIL: boot 2 did not save as it quit"; failed=1; }

# The dump tool (#40) prints the save it left: the current format, its objects,
# never a login's hash.
if ! timeout 120 "$godot" --headless --log-file "$work/engine/godot.log" --path "$project" --dump-save=smoke --save-dir="$work/saves" \
		>"$work/dump.txt" 2>"$work/dump.err"; then
	echo "FAIL: --dump-save exited with an error"
	cat "$work/dump.err"
	failed=1
fi
format="$(grep -oE '^format [0-9]+' "$work/dump.txt")"
dumped_objects="$(grep -oE '^== objects: [0-9]+ rows? ==' "$work/dump.txt" | grep -oE '[0-9]+')"
echo "Save restart: dump shows ${format:-no format}, ${dumped_objects:-no} object rows"
if [ -z "$format" ] || [ -z "$dumped_objects" ] || [ "$dumped_objects" -lt "${saved_objects:-1}" ]; then
	echo "FAIL: the dump is missing the save's format or objects"
	failed=1
fi

if [ "$failed" -ne 0 ]; then
	echo "Save restart smoke failed. Logs: $work (kept)"
	trap - EXIT
	exit 1
fi
echo "Save restart: OK"
