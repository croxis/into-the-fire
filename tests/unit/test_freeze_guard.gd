extends GutTest
## A server that froze runs the ticks it missed, or after long goes on from the
## tick it stopped at: it never skips any (FreezeGuard). A skipped tick moves
## stations on rails, not ships.

var guard: FreezeGuard
var ran: Array[int]
var _before: Array


func before_each() -> void:
	_before = [NetworkTime._tick, NetworkTime._initial_sync_done, NetworkTime._was_paused,
			NetworkTime._clock_stretch_factor]
	NetworkTime._initial_sync_done = true
	NetworkTime._was_paused = false
	ran = []
	NetworkTime.on_tick.connect(_note)
	guard = FreezeGuard.new()
	add_child_autofree(guard)
	guard.set_physics_process(false)  # Checked by hand.


func after_each() -> void:
	NetworkTime.on_tick.disconnect(_note)
	NetworkTime._tick = _before[0]
	NetworkTime._initial_sync_done = _before[1]
	NetworkTime._was_paused = _before[2]
	NetworkTime._clock_stretch_factor = _before[3]


func _note(_delta: float, tick: int) -> void:
	ran.append(tick)


## The server's clocks at tick 5000, its last loop [param seconds] ago.
func _freeze(seconds: float) -> void:
	NetworkTime._tick = 5000
	var time := 5000.5 / 60.0
	NetworkTimeSynchronizer._clock.set_time(time + seconds)
	NetworkTime._clock.set_time(time)
	NetworkTime._clock.last_step -= seconds
	NetworkTime._last_process_time = time
	NetworkTime._next_tick_time = time + 0.001


func test_a_server_frozen_for_seconds_runs_every_tick_it_missed() -> void:
	_freeze(2.5)
	NetworkTime._clock_stretch_factor = 1.25  # Its clock was running fast to keep level.
	for i in 25:  # Physics frames, 8 ticks each at most.
		guard.check()
		NetworkTime._loop()
	assert_gte(ran.size(), 149, "2.5 s of ticks, and any due since")
	assert_eq(ran, range(5000, 5000 + ran.size()) as Array[int], "each once, in order")
	assert_almost_eq(NetworkTime.tick / 60.0, NetworkTimeSynchronizer.get_time(), 0.05, "level with its clock, not past it")


func test_a_server_frozen_for_long_goes_on_from_where_it_stopped() -> void:
	_freeze(3600.0)
	guard.check()
	NetworkTime._loop()
	assert_eq(NetworkTime.tick, 5000 + ran.size(), "none skipped")
	assert_lt(ran.size(), 2, "nor an hour run")
	assert_almost_eq(NetworkTimeSynchronizer.get_time(), 5000.5 / 60.0, 0.05, "players joining get this time")


func test_netfox_is_as_it_was_once_the_world_is_gone() -> void:
	guard.check()
	assert_eq(NetworkTime.stall_threshold, INF)
	remove_child(guard)
	assert_eq(NetworkTime.stall_threshold, 1.0)
