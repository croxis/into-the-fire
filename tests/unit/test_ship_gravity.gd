extends GutTest
## Ships feel their system's gravity (star systems step 3): Ephemeris.gravity_at,
## patched conics (the SOI body's pull plus its own acceleration on its rails),
## added to their flight on the server and in the pilot's replays alike. Ran:
## Babylon 5 orbits Epsilon III, curving at about 0.154 m/s².

const Ticks := preload("res://tests/unit/ticks.gd")

var stepper: ZoneStepper
var system: System


func before_each() -> void:
	stepper = ZoneStepper.new()
	add_child_autofree(stepper)
	system = Content.instantiate(&"b5:ran") as System
	add_child_autofree(system)
	stepper.add_zone(system)


func _b5(tick: float) -> Vector3:
	return system.ephemeris.position_of(&"babylon_5", System.seconds_at(tick))


func _fighter_beside_b5(tick: int) -> Ship:
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	system.add_ship(fighter)
	fighter.place(Transform3D(Basis(), _b5(tick) + Vector3(0, 500, 0)))
	fighter.linear_velocity = system.ephemeris.velocity_of(&"babylon_5", System.seconds_at(tick))
	return fighter


func test_a_coasting_ship_beside_babylon_5_keeps_up_with_it() -> void:
	# Both fall round Epsilon III: without gravity the fighter flew straight on
	# while B5 curved away, 7.7 m in 10 s and 280 m in a minute.
	var fighter := _fighter_beside_b5(0)
	await Ticks.run(600, 0, 4)
	Ticks.excuse_jolt_job_pool(get_errors())
	assert_almost_eq(fighter.global_position - _b5(600), Vector3(0, 500, 0), Vector3.ONE * 0.5,
			"still 500 m above B5 after 10 s")


func test_the_force_is_its_mass_times_the_gravity_where_it_is() -> void:
	var fighter := _fighter_beside_b5(0)
	await Ticks.run(1, 0)  # Its flight (mass) is set up on its first tick.
	var s := FlightIntegrator.FlightState.new()
	s.transform = fighter.global_transform
	var g := system.ephemeris.gravity_at(s.transform.origin, System.seconds_at(100))
	assert_almost_eq(g.length(), 0.347, 0.002, "Epsilon III's pull at B5's orbit")
	assert_almost_eq(fighter.outside_force(s, Vector3.ZERO, 100), g / fighter.flight.inverse_mass,
			Vector3.ONE * 1e-6)


func test_a_system_without_bodies_has_no_gravity() -> void:
	var plain: System = load("res://systems/system_template.tscn").instantiate()
	add_child_autofree(plain)
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	plain.add_ship(fighter)
	var s := FlightIntegrator.FlightState.new()
	assert_eq(fighter.outside_force(s, Vector3.ZERO, 100), Vector3.ZERO)


func test_the_pilots_replay_falls_as_the_server_flies() -> void:
	# A replay without gravity drifts from the server's flight by 0.5 g t²:
	# 31 cm over 2 s, so a correction at every server state.
	var fighter := _fighter_beside_b5(0)
	fighter.prediction_forced = true  # Records its (empty) input, as the pilot's client does.
	var start := FlightIntegrator.FlightState.new()
	start.transform = fighter.global_transform
	start.linear_velocity = fighter.linear_velocity
	await Ticks.run(120, 1, 4)
	Ticks.excuse_jolt_job_pool(get_errors())
	var replayed := fighter.reconciler.prediction.reconcile(start, 0, 120, fighter.flight, Ticks.DT,
			fighter.replay_thrust, fighter.outside_force)
	assert_almost_eq(replayed.transform.origin, fighter.global_position, Vector3.ONE * 0.01)
	var straight := start.transform.origin + start.linear_velocity * 120 * Ticks.DT
	assert_gt(replayed.transform.origin.distance_to(straight), 0.25, "and it did fall")
