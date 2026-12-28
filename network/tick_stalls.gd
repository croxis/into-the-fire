class_name TickStalls
extends RefCounted
## Server: notices when the ticks stop for a moment (a long frame, a busy machine) and
## says for how long. Every client sees such a stall as a jump in its ping, just as it
## sees a link that stops: with this line at that moment in the server's log it was the
## server, without it the network or the client (issue 100).

## Real time between two tick loops that counts as a stall. They come every 17 ms; the
## server's cushion of inputs covers 33 ms and up (InputChannel).
const STALL_USEC := 100_000
## At most one line in this time. The first stall is logged at once, those after it
## together.
const QUIET_USEC := 5_000_000

var _last := -1
var _count := 0
var _longest := 0
var _quiet_until := 0


## A tick loop starts at [param now] (real time, microseconds). Returns the line to log, or "".
func tick_loop(now: int) -> String:
	var gap := now - _last if _last >= 0 else 0
	_last = now
	if gap >= STALL_USEC:
		_count += 1
		_longest = maxi(_longest, gap)
	if _count == 0 or now < _quiet_until:
		return ""
	var line := "The server fell behind: no ticks for %d ms" % roundi(_longest / 1000.0)
	if _count > 1:
		line = "The server fell behind %d times: no ticks for up to %d ms" % [_count, roundi(_longest / 1000.0)]
	_count = 0
	_longest = 0
	_quiet_until = now + QUIET_USEC
	return line


## Ticks aren't watched just now (nobody is connected, the world is paused): the time
## until the next loop isn't a stall.
func reset() -> void:
	_last = -1
	_count = 0
	_longest = 0
