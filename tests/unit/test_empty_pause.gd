extends GutTest
## A dedicated server's world stands still while nobody is connected (EmptyPause).
## That a joining player wakes it: tests/smoke/join_smoke.sh.

var galaxy: Galaxy
var pause: EmptyPause
var _tick: int


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	pause = galaxy.empty_pause
	_tick = NetworkTime._tick


func after_each() -> void:
	pause.resume()
	get_tree().paused = false
	NetworkTime._tick = _tick


func test_it_is_off_unless_asked_for() -> void:
	galaxy.active_galaxy = true
	assert_false(pause.enabled)
	assert_false(pause.should_pause(0))


func test_it_waits_for_a_built_world_and_for_everyone_to_leave() -> void:
	await wait_until(Content.ships_ready, 30.0)
	pause.enabled = true
	assert_false(pause.should_pause(0), "no world yet: its scenes must load")
	galaxy.active_galaxy = true
	assert_true(pause.should_pause(0))
	assert_false(pause.should_pause(1), "someone is here")
	galaxy._ending = true
	assert_false(pause.should_pause(0), "a restart takes a few frames: let it finish")
	galaxy._ending = false
	galaxy.listen_host = true
	assert_false(pause.should_pause(0), "the host plays here too")


func test_the_clock_goes_on_from_the_tick_it_stopped_at() -> void:
	# netfox takes its tick from real time after a pause: an empty night would
	# skip every countdown and orbit hours ahead.
	NetworkTime._tick = 5000
	NetworkTimeSynchronizer._clock.set_time(5000 / 60.0)
	pause.pause()
	assert_true(get_tree().paused)
	OS.delay_msec(300)  # 18 ticks of real time.
	pause.resume()
	assert_false(get_tree().paused)
	assert_eq(NetworkTime.seconds_to_ticks(NetworkTimeSynchronizer.get_time()), 5000)
	assert_eq(NetworkTime.tick, 5000)


func test_ticks_keep_their_pace_after_a_pause() -> void:
	# netfox's tick clock is another one: left to run on, it was the pause ahead
	# and ticks ran at 0.8 of their speed until it was made up (5 x the pause).
	NetworkTime._tick = 5000
	NetworkTimeSynchronizer._clock.set_time(5000 / 60.0)
	NetworkTime._clock.set_time(5000 / 60.0)
	NetworkTime._last_process_time = 5000 / 60.0
	NetworkTime._next_tick_time = 5000 / 60.0 + 0.01
	pause.pause()
	OS.delay_msec(300)
	pause.resume()
	NetworkTime._clock.step()  # As its next loop does first.
	# Within 0.1 s: a busy machine takes a while to get here, but not the pause.
	assert_almost_eq(NetworkTime._clock.get_time(), NetworkTimeSynchronizer.get_time(), 0.01)
	assert_almost_eq(NetworkTime._last_process_time, NetworkTime._clock.get_time(), 0.1, "no pause seen")
	assert_almost_eq(NetworkTime._next_tick_time - NetworkTime._clock.get_time(), 0.01, 0.1, "the next tick is due as it was")


func test_no_tick_is_skipped_after_a_pause() -> void:
	# netfox counts its tick anew from the clock after a pause: past half a tick
	# later it was one on, never run. Stations on rails moved, ships didn't: 46 m
	# at Babylon 5 for each pause (2026-12-20).
	NetworkTime._tick = 5000
	NetworkTimeSynchronizer._clock.set_time(5000 / 60.0)
	NetworkTime._clock.set_time(5000 / 60.0)
	NetworkTime._last_process_time = 5000 / 60.0
	NetworkTime._next_tick_time = 5000 / 60.0 + 0.001
	pause.pause()
	pause.resume()
	OS.delay_msec(12)  # Most of a tick passes before its next loop.
	var ran: Array[int] = []
	var note := func(_delta: float, tick: int) -> void: ran.append(tick)
	NetworkTime.on_tick.connect(note)
	NetworkTime._loop()
	NetworkTime.on_tick.disconnect(note)
	assert_eq(ran, [5000] as Array[int], "it goes on with the tick it stopped at")
	assert_eq(NetworkTime.tick, 5001)


func test_resuming_a_running_world_leaves_its_clock_alone() -> void:
	NetworkTimeSynchronizer._clock.set_time(1234.0)
	pause.resume()
	assert_almost_eq(NetworkTimeSynchronizer.get_time(), 1234.0, 0.05)
