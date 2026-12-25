extends GutTest
## The helper that runs netfox ticks by hand (ticks.gd).

const Ticks := preload("res://tests/unit/ticks.gd")

var _read: Array[int] = []


func _note(_dt: float, _tick: int) -> void:
	_read.append(NetworkTime.tick)


func test_the_game_clock_reads_the_tick_being_run() -> void:
	# A clock left standing for 20 ticks showed pilots a moving gate where it was 900 m
	# ago: they missed it in tests, never in the game (2026-12-24).
	var before := NetworkTime.tick
	var steps: Array[Signal] = [NetworkTime.before_tick, NetworkTime.on_tick, NetworkTime.after_tick]
	for step in steps:
		step.connect(_note)
	await Ticks.run(3, 500, 10)
	for step in steps:
		step.disconnect(_note)
	assert_eq(_read, [500, 500, 500, 501, 501, 501, 502, 502, 502] as Array[int])
	assert_eq(NetworkTime.tick, before, "put back, so tests don't change each other's clock")
