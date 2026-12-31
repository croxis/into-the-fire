# Shared by the smoke scripts. Source it; it defines functions only.

# Removes the colour codes the game's logger writes, in place.
strip_colours() {
	sed -i 's/\x1b\[[0-9;]*m//g' "$1"
}

# Prints the error lines in LOG that no pattern in the KNOWN files matches.
# Known files hold extended regexes, one per line; lines starting with # are comments.
# Usage: unexpected_errors LOG KNOWN...
unexpected_errors() {
	local log="$1"
	shift
	local errors patterns
	errors="$(grep -E '^(ERROR|SCRIPT ERROR|USER ERROR|USER SCRIPT ERROR):|Parse Error' "$log" || true)"
	patterns="$(cat "$@" | grep -vE '^\s*(#|$)' || true)"
	if [ -n "$patterns" ] && [ -n "$errors" ]; then
		errors="$(printf '%s\n' "$errors" | grep -vEf <(printf '%s\n' "$patterns") || true)"
	fi
	if [ -n "$errors" ]; then
		printf '%s\n' "$errors" | sort | uniq -c | sort -rn
	fi
}

# Writes a server.cfg with the default settings to FILE, for --config=FILE. A dedicated server with no
# server.cfg only writes one and quits (entry.gd), as it always would in CI's fresh checkout. The server writes
# it itself, as one missing a newer setting stops it too. It also keeps the tests off your own server.cfg.
# Usage: write_server_config GODOT PROJECT FILE (absolute; one already there is replaced)
write_server_config() {
	local godot="$1" project="$2" file="$3" log
	rm -f "$file"
	log="$(timeout 120 "$godot" --headless --log-file "$file.log" --path "$project" --quit-after 600 --server --no-save \
		--config="$file" 2>&1)"
	if [ ! -s "$file" ] || ! grep -qF "server.cfg created" <<<"$log"; then
		echo "FAIL: the server's first start did not write server.cfg"
		tail -n 50 <<<"$log"
		return 1
	fi
}
