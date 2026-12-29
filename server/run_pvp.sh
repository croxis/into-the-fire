#!/usr/bin/env bash
# Into The Fire: dedicated server running the PVP scenario. Keep this script next to itf.x86_64
# and run it there. The other settings are in server.cfg beside the game; the first start writes
# it and stops so you can review it. Stop the server with Ctrl+C.

cd "$(dirname "$0")" || exit 1
if [[ ! -x ./itf.x86_64 ]]; then
	echo "itf.x86_64 not found next to this script." >&2
	exit 1
fi

exec ./itf.x86_64 --headless --server --scenario=b5:pvp "$@"
