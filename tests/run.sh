#!/usr/bin/env bash
# Runs the GUT unit tests and prints a short report: one line when everything
# passes; otherwise each failing test's own output (errors, backtraces, logs)
# and the totals. The full log is kept for anything the report leaves out.
#
# Usage: GODOT=/path/to/godot tests/run.sh [NAME] [GUT options...]
#   NAME          only scripts whose file name contains NAME (same as -gselect=NAME)
#   GUT options   passed through, e.g. -gunit_test_name=rotation
# Env:   GODOT (default: godot), TEST_LOG (default: temp file)
#        SHARD=i/n runs only slice i of n of the test scripts, dealt so that the slices
#        take about as long as each other (times: tests/unit_times.txt).
#        FLIGHTS=only runs just the long flight tests, FLIGHTS=skip all the others.
#        LIST=1 prints the scripts of that slice, and runs nothing (it ignores NAME).
# Exit:  GUT's exit code (0 when every test passed).
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
project="$(cd "$here/.." && pwd)"
godot="${GODOT:-godot}"
log="${TEST_LOG:-$(mktemp --suffix=.gut.log)}"

args=()
if [ $# -gt 0 ] && [[ "$1" != -* ]]; then
	args+=("-gselect=$1")
	shift
fi
args+=("$@")

# The scripts of slice $1 of $2, one a line. Every script under tests/unit is dealt to
# exactly one slice: the list comes from the folder, and the times file only says how
# heavy each one is. A script it doesn't know counts as a short one until it is measured.
# Dealing: longest first, each to the slice with the least to do so far.
LONG_FLIGHT=10   # Seconds from which a script counts as a long flight.
scripts() {
	(cd "$project" && find tests/unit -name 'test_*.gd') | LC_ALL=C sort |
		awk -v times="$here/unit_times.txt" '
			BEGIN { while ((getline line < times) > 0) if (split(line, f, " ") == 2 && f[1] ~ /^[0-9.]+$/) took[f[2]] = f[1] }
			{ name = $0; sub(/^tests\/unit\//, "", name); print (name in took ? took[name] : 1), $0 }' |
		LC_ALL=C sort -k1,1nr -k2,2 |
		awk -v index_="$1" -v total="$2" -v flights="${FLIGHTS:-}" -v long="$LONG_FLIGHT" '
			flights == "only" && $1 < long { next }
			flights == "skip" && $1 >= long { next }
			{
				least = 1
				for (i = 2; i <= total; i++) if (load[i] + 0 < load[least] + 0) least = i
				load[least] += $1
				if (least == index_) print $2
			}' |
		LC_ALL=C sort
}

# Without a slice, GUT reads .gutconfig.json (every script under tests/unit).
# With one, the config is skipped and the slice's scripts are listed explicitly.
config=(-gconfig=.gutconfig.json)
if [ -n "${FLIGHTS:-}" ] && [[ "$FLIGHTS" != only && "$FLIGHTS" != skip ]]; then
	echo "FAIL: FLIGHTS must be only or skip, got: $FLIGHTS"
	exit 2
fi
if [ -n "${SHARD:-}${FLIGHTS:-}${LIST:-}" ]; then
	shard="${SHARD:-1/1}"
	index="${shard%/*}"
	total="${shard#*/}"
	if ! [[ "$index" =~ ^[0-9]+$ && "$total" =~ ^[0-9]+$ ]] || [ "$index" -lt 1 ] || [ "$index" -gt "$total" ]; then
		echo "FAIL: SHARD must look like 2/3 (1 to 3 here), got: $shard"
		exit 2
	fi
	mapfile -t mine < <(scripts "$index" "$total")
	if [ -n "${LIST:-}" ]; then
		printf '%s\n' "${mine[@]}"
		exit 0
	fi
	if [ "${#mine[@]}" -eq 0 ]; then
		echo "FAIL: no test scripts in this slice"
		exit 1
	fi
	config=(-gconfig= -gexit -glog=1 "-gtest=$(IFS=,; echo "${mine[*]/#/res://}")")
fi

# --fixed-fps 60: every frame is exactly 1/60 s of game time and the next starts as soon
# as it is done, instead of waiting for the wall clock. Flights stop costing their real
# length, and a slow machine no longer gives them longer frames than a fast one.
# What runs outside the game's clock (sockets, threads) needs Ticks.until_real.
# --log-file: never the game's own log folder. Godot keeps only the newest few there, and
# test runs pushed a playtest's log out (#101).
own_log="$(mktemp -d)"
trap 'rm -rf "$own_log"' EXIT
# Nor its own user:// folder, where the player's settings and key bindings are: a headless
# run writes there (#95).
mkdir "$own_log/data"
export XDG_DATA_HOME="$own_log/data"
timeout 900 "$godot" --headless --log-file "$own_log/godot.log" --fixed-fps 60 --path "$project" -s addons/gut/gut_cmdln.gd \
	"${config[@]}" -gdisable_colors -ghide_orphans "${args[@]}" >"$log" 2>&1
status=$?

# GUT colours a few lines before it reads -gdisable_colors; strip what is left.
sed -i 's/\x1b\[[0-9;]*m//g' "$log"

# GUT skips a test script that fails to load (a parse error) and can still
# report every remaining test as passed.
broken="$(grep -oE 'Failed to load script "res://tests/[^"]+"' "$log" | sort -u)"
if [ -n "$broken" ]; then
	echo "FAIL: test scripts that did not load (GUT skipped them):"
	printf '%s\n' "$broken"
	grep -E -A2 'Parse Error' "$log" | grep -vE 'GDScript backtrace|^--$' | head -n 20
	echo "Full log: $log"
	exit 1
fi
if grep -qE 'Nothing was run|Could not find script matching' "$log"; then
	echo "FAIL: no tests matched the selection: ${args[*]}"
	exit 1
fi
if ! grep -q '^= Run Summary' "$log"; then
	# GUT never got to its summary: a crash, a parse error or a timeout.
	echo "FAIL: GUT did not finish (exit $status). Last lines of $log:"
	tail -n 40 "$log"
	exit $(( status == 0 ? 1 : status ))
fi

awk -v status="$status" -v logfile="$log" '
	# Collect each test'"'"'s output; print the block only if the test failed.
	function flush() {
		if (failed) {
			printf "%s :: %s\n", script, test
			for (i = 1; i <= n && i <= 60; i++) print block[i]
			if (n > 60) printf "    ... %d more lines in the log\n", n - 60
			print ""
		}
		n = 0; failed = 0; test = ""
	}
	/^= Run Summary/ { flush(); summary = 1; next }
	summary {
		if ($1 == "Scripts" || $1 == "Tests" || $1 == "Passing" || $1 == "Failing" ||
				$1 == "Risky" || $1 == "Pending" || $1 == "Asserts" || $1 == "Time")
			totals = totals (totals == "" ? "" : ", ") $0
		if (/^---- /) result = $0
		next
	}
	/^res:\/\/tests\// { flush(); script = $0; next }
	/^\* test_/ { flush(); test = substr($0, 3); next }
	/^[0-9]+\/[0-9]+ passed\.$/ { flush(); next }
	test != "" {
		if (/\(res:\/\/addons\/gut\//) next   # GUT'"'"'s own stack frames
		if (/\[Failed\]/) failed = 1
		block[++n] = $0
	}
	END {
		gsub(/ +/, " ", totals)
		if (status == 0) printf "PASS: %s\n", totals
		else printf "FAIL: %s\n%s\nFull log: %s\n", totals, result, logfile
	}
' "$log"

exit "$status"
