extends GutTest
## TickStalls: the server's log says when its ticks stopped for a moment (issue 100).

const FRAME := 16_667  # Microseconds.

var stalls: TickStalls
var now := 0


func before_each() -> void:
	stalls = TickStalls.new()
	now = 1_000_000
	stalls.tick_loop(now)


## Tick loops every frame for [param seconds]; the lines they log.
func _run(seconds: float) -> Array[String]:
	var lines: Array[String] = []
	for i in roundi(seconds * 60.0):
		_after(FRAME, lines)
	return lines


func _after(usec: int, lines: Array[String]) -> void:
	now += usec
	var line := stalls.tick_loop(now)
	if line:
		lines.append(line)


func test_steady_ticks_log_nothing() -> void:
	assert_eq(_run(20.0), [] as Array[String])


func test_a_stall_is_logged_at_once_with_its_length() -> void:
	var lines: Array[String] = []
	_after(412_000, lines)
	assert_eq(lines, ["The server fell behind: no ticks for 412 ms"] as Array[String])
	assert_eq(_run(20.0), [] as Array[String], "once")


func test_many_stalls_share_a_line_every_five_seconds() -> void:
	var lines: Array[String] = []
	for i in 100:  # 20 s of nothing but stalls.
		_after(300_000 if i == 10 else 200_000, lines)
	assert_eq(lines.size(), 4)
	assert_eq(lines[1], "The server fell behind 25 times: no ticks for up to 300 ms")


func test_time_not_watched_is_no_stall() -> void:
	# Nobody connected: the world pauses, for hours perhaps.
	stalls.reset()
	var lines: Array[String] = []
	_after(3_600_000_000, lines)
	assert_eq(lines, [] as Array[String])


func test_the_network_watches_the_tick_loop() -> void:
	var network: Node = autofree(preload("res://network/network.gd").new())
	network._ready()
	assert_true(NetworkTime.before_tick_loop.is_connected(network._watch_ticks))
