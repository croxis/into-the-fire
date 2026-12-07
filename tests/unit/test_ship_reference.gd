extends GutTest
## What "stopped" means for a ship (star systems step 4, ShipReference): beside
## Babylon 5 its velocity, out past its 300 km frame Epsilon III's. Flight
## assist, the HUD's speed, AI holding still and a jump's carried speed are all
## relative to it. Ran: B5 orbits Epsilon III at 2,257 m/s.

const Ticks := preload("res://tests/unit/ticks.gd")

var stepper: ZoneStepper
var system: System


func before_each() -> void:
	stepper = ZoneStepper.new()
	add_child_autofree(stepper)
	system = Content.instantiate(&"b5:ran") as System
	add_child_autofree(system)
	stepper.add_zone(system)


func _b5_velocity(tick: float) -> Vector3:
	return system.ephemeris.velocity_of(&"babylon_5", System.seconds_at(tick))


## A point [param metres] from B5 at [param tick], away from Epsilon III.
func _beside_b5(metres: float, tick: float) -> Vector3:
	var t := System.seconds_at(tick)
	var b5 := system.ephemeris.position_of(&"babylon_5", t)
	var planet := system.ephemeris.position_of(&"epsilon_iii", t)
	return b5 + (b5 - planet).normalized() * metres


func _fighter(at: Vector3, velocity: Vector3) -> Ship:
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	system.add_ship(fighter)
	fighter.place(Transform3D(Basis(), at))
	fighter.linear_velocity = velocity
	return fighter


## Holds autobreak on with no throttle, as a pilot hands its helm input in
## before_tick each tick (the helm writes its assisted throttle back).
func _pilot_braking(fighter: Ship) -> void:
	var helm: HelmCapability = fighter._helms()[0]
	helm.autobreak = true
	var hand_input := func(_dt: float, _tick: int) -> void: helm.throttle = Vector3.ZERO
	NetworkTime.before_tick.connect(hand_input)
	_inputs.append(hand_input)


var _inputs: Array[Callable] = []


func after_each() -> void:
	for c in _inputs:
		if NetworkTime.before_tick.is_connected(c):
			NetworkTime.before_tick.disconnect(c)
	_inputs.clear()


func test_near_babylon_5_stopped_means_moving_with_it() -> void:
	var fighter := _fighter(_beside_b5(500.0, 0), _b5_velocity(0))
	await Ticks.run(1, 0)
	assert_eq(fighter.reference.body, &"babylon_5")
	assert_eq(fighter.reference_name(), "BABYLON 5")
	assert_almost_eq(fighter.reference_velocity(1), _b5_velocity(1), Vector3.ONE * 1e-6)
	assert_almost_eq(fighter.relative_velocity().length(), 0.0, 0.5, "the HUD reads still")


func test_autobreak_stops_it_beside_babylon_5_not_in_the_system() -> void:
	# Braking against the system frame, it burned its engines flat out trying
	# to shed B5's 2.26 km/s orbit.
	var fighter := _fighter(_beside_b5(500.0, 0), _b5_velocity(0) + Vector3(20, 0, 0))
	_pilot_braking(fighter)
	await Ticks.run(600, 0, 4)
	Ticks.excuse_jolt_job_pool(get_errors())
	var relative := fighter.linear_velocity - _b5_velocity(600)
	assert_lt(relative.length(), 0.5, "stopped relative to B5")
	assert_gt(fighter.linear_velocity.length(), 2000.0, "still going round with it")


func test_a_change_of_body_eases_over_three_seconds() -> void:
	var reference := ShipReference.new()
	var e := system.ephemeris
	reference.update(e, _beside_b5(290e3, 1000.0), System.seconds_at(1000.0), 1000)
	assert_eq(reference.body, &"babylon_5")
	reference.update(e, _beside_b5(320e3, 1000.0), System.seconds_at(1001.0), 1001)
	assert_eq(reference.body, &"babylon_5", "just past its frame: stays (hysteresis)")
	reference.update(e, _beside_b5(340e3, 1000.0), System.seconds_at(1002.0), 1002)
	assert_eq(reference.body, &"epsilon_iii")
	var b5 := _b5_velocity(1002.0)
	var planet := e.velocity_of(&"epsilon_iii", System.seconds_at(1002.0))
	assert_almost_eq(reference.velocity_at(e, 1002, System.seconds_at(1002.0)), b5, Vector3.ONE * 1e-3,
			"starts at B5's")
	var half := 1002 + ShipReference.EASE_TICKS / 2
	assert_almost_eq(reference.velocity_at(e, half, System.seconds_at(1002.0)), b5.lerp(planet, 0.5),
			Vector3.ONE * 1e-3, "halfway")
	assert_almost_eq(reference.velocity_at(e, 1002 + ShipReference.EASE_TICKS, System.seconds_at(1002.0)),
			planet, Vector3.ONE * 1e-6, "then Epsilon III's")


func test_without_bodies_stopped_is_still() -> void:
	var plain: System = load("res://systems/system_template.tscn").instantiate()
	add_child_autofree(plain)
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	plain.add_ship(fighter)
	assert_eq(fighter.reference_velocity(), Vector3.ZERO)
	assert_eq(fighter.reference_name(), "")


func test_the_pilots_replay_brakes_as_the_server_does() -> void:
	# Replays work out assist from the replayed state: relative to B5 too, or
	# every autobreak tick mispredicted.
	var fighter := _fighter(_beside_b5(500.0, 0), _b5_velocity(0) + Vector3(20, 0, 0))
	_pilot_braking(fighter)
	fighter.prediction_forced = true
	await Ticks.run(1, 0)
	var start := FlightIntegrator.FlightState.new()
	start.transform = fighter.global_transform
	start.linear_velocity = fighter.linear_velocity
	start.angular_velocity = fighter.angular_velocity
	await Ticks.run(120, 1, 4)
	Ticks.excuse_jolt_job_pool(get_errors())
	var replayed := fighter.reconciler.prediction.reconcile(start, 0, 120, fighter.flight, Ticks.DT,
			fighter.replay_thrust, fighter.outside_force)
	assert_almost_eq(replayed.transform.origin, fighter.global_position, Vector3.ONE * 0.05)
	assert_almost_eq(replayed.linear_velocity, fighter.linear_velocity, Vector3.ONE * 0.01)


func test_a_jump_carries_its_speed_relative_to_babylon_5() -> void:
	var fighter := _fighter(_beside_b5(500.0, 0), _b5_velocity(0) + Vector3(0, 0, -300))
	await Ticks.run(1, 0)
	assert_almost_eq(JumpEntrance.exit_speed(fighter), 300.0, 1.0, "not B5's orbit added")
