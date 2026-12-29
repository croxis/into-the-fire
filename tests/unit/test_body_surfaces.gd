extends GutTest
## The planets, moons and stars of a system are solid (BodySurfaces): a sphere of
## the body's radius_km that ships hit, moving with the body. Stations and gates
## are bodies too (mass 0) but get none: their own hulls are what ships hit.

const Ticks := preload("res://tests/unit/ticks.gd")

var stepper: ZoneStepper
var system: System


func before_each() -> void:
	stepper = ZoneStepper.new()
	add_child_autofree(stepper)


func _system(content_id: StringName) -> System:
	system = Content.instantiate(content_id) as System
	add_child_autofree(system)
	stepper.add_zone(system)
	return system


func _radius(body: StringName) -> float:
	return system.ephemeris.system.find(body).radius_km * 1000.0


func _centre(body: StringName, tick: float) -> Vector3:
	return system.ephemeris.position_of(body, System.seconds_at(tick))


## A fighter 200 m over [param body], falling on it at [param speed] m/s as seen
## from the body, run for 2 s. Returns its lowest and last heights, in metres.
func _dive(body: StringName, speed: float) -> Array[float]:
	var up := Vector3.UP
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(fighter)
	await Ticks.run(1, 0)
	fighter.place(Transform3D(Basis(), _centre(body, 1) + up * (_radius(body) + 200.0)))
	fighter.linear_velocity = system.ephemeris.velocity_of(body, System.seconds_at(1)) - up * speed
	var lowest := INF
	var height := 0.0
	for tick in range(1, 121):
		await Ticks.run(1, tick)
		height = fighter.global_position.distance_to(_centre(body, tick + 1)) - _radius(body)
		lowest = minf(lowest, height)
	return [lowest, height]


func test_a_fighter_cannot_fly_into_a_planet() -> void:
	_system(&"b5:ran")
	var heights := await _dive(&"epsilon_iii", 300.0)
	assert_between(heights[0], -10.0, 30.0, "it reached the surface and stayed out")


func test_a_fighter_cannot_fly_into_a_moving_moon() -> void:
	_system(&"b5:ran")
	var heights := await _dive(&"epsilon_iii_moon", 300.0)
	assert_between(heights[0], -10.0, 30.0, "it reached the surface and stayed out")
	assert_between(heights[1], -10.0, 60.0, "and is not flung off it")


func test_a_fighter_cannot_fly_into_a_star() -> void:
	_system(&"b5:sol_system")
	var heights := await _dive(&"sun", 300.0)
	assert_between(heights[0], -100.0, 100.0, "it reached the surface and stayed out")


func test_stations_and_gates_get_no_surface() -> void:
	_system(&"b5:ran")
	var surfaces := system.get_node(^"BodySurfaces")
	assert_not_null(surfaces.surface_of(&"epsilon_iii"))
	assert_null(surfaces.surface_of(&"babylon_5"))
	assert_null(surfaces.surface_of(&"jump_gate"))
