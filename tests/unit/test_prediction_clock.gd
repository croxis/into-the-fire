extends GutTest
## PredictionClock: on the pilot's client, how many ticks ahead of this
## machine's tick its predicted ship is (the server applies our input for tick
## N at its tick N + k). Things on rails are placed at that time there, so the
## ship and a moving station (Babylon 5, 37.6 m a tick) agree.


## Runs the clock from [param from] to [param to], a tick at a time.
func _run(clock: PredictionClock, from: int, to: int) -> float:
	var at := 0.0
	for t in range(from, to + 1):
		at = clock.tick_for(t)
	return at


func test_with_no_reports_it_is_this_machines_tick() -> void:
	var clock := PredictionClock.new()
	assert_eq(clock.tick_for(100), 100.0)


func test_reports_ease_in_even_the_first() -> void:
	# Snapped, Babylon 5 jumped k x 37.6 m on the pilot's client (263 m at k = 7).
	var clock := PredictionClock.new()
	clock.tick_for(100)
	clock.observe(7)
	assert_almost_eq(clock.tick_for(101), 101.0 + PredictionClock.EASE_PER_TICK, 1e-9)
	assert_almost_eq(clock.tick_for(110), 110.0 + 10 * PredictionClock.EASE_PER_TICK, 1e-9)
	assert_almost_eq(_run(clock, 111, 300), 307.0, 1e-9, "there in the end")
	clock.observe(3)
	assert_almost_eq(clock.tick_for(301), 308.0 - PredictionClock.EASE_PER_TICK, 1e-9, "and back")


func test_asking_twice_in_one_tick_eases_once() -> void:
	var clock := PredictionClock.new()
	clock.tick_for(10)
	clock.observe(4)
	var first := clock.tick_for(11)
	assert_eq(clock.tick_for(11), first, "every object on rails asks each tick")
	assert_almost_eq(clock.offset(), first - 11.0, 1e-9)


func test_without_reports_it_goes_back_to_this_machines_tick() -> void:
	# Reports come only while we pilot: after leaving the helm, being destroyed
	# or docking, a stale k would keep B5 off where the server has it.
	var clock := PredictionClock.new()
	clock.tick_for(0)
	clock.observe(5)
	_run(clock, 1, 100)
	assert_almost_eq(clock.offset(), 5.0, 1e-9)
	var settled := _run(clock, 101, 100 + PredictionClock.STALE_TICKS + 100)
	assert_almost_eq(settled, 200.0 + PredictionClock.STALE_TICKS, 1e-9)
