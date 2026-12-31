extends GutTest
## OrbitRails: a station or gate rides its body's Kepler rails in its system's
## Ephemeris, set from the tick on the server and on every client alike, so it
## needs no snapshots (star systems step 2). Uses Ran (b5:ran): B5 and the gate
## at about 1.58e11 m from the star, moving 2,257 m/s.

const Ticks := preload("res://tests/unit/ticks.gd")

var stepper: ZoneStepper
var system: System


func before_each() -> void:
	stepper = ZoneStepper.new()
	add_child_autofree(stepper)
	system = Content.instantiate(&"b5:ran") as System
	add_child_autofree(system)
	stepper.add_zone(system)


## [param content_id] put on the rails of [param body], as ScenarioLoader does.
func _on_rails(content_id: StringName, body: StringName) -> SpaceObject:
	var object := Content.instantiate(content_id) as SpaceObject
	(object.get_component(OrbitRails) as OrbitRails).body_id = body
	if object is Ship:
		system.add_station(object)
	else:
		system.add_object(object)
	return object


func _body_at(body: StringName, tick: float) -> Vector3:
	return system.ephemeris.position_of(body, System.seconds_at(tick))


func test_babylon_5_and_the_gate_have_rails_that_start_free() -> void:
	for id in [&"b5:babylon_5", &"b5:jump_gate"]:
		var object := Content.instantiate(id) as SpaceObject
		var rails := object.get_component(OrbitRails) as OrbitRails
		assert_not_null(rails, id)
		if rails:
			assert_eq(rails.body_id, &"", id)
		assert_false(object.on_rails(), id)
		object.free()


func test_it_starts_on_its_body_at_once() -> void:
	var gate := _on_rails(&"b5:jump_gate", &"jump_gate")
	assert_true(gate.on_rails())
	assert_almost_eq(gate.global_position, _body_at(&"jump_gate", NetworkTime.tick), Vector3.ONE * 1e-3)
	assert_gt(gate.global_position.length(), 1.0 * Kepler.AU, "out at Epsilon III, not at the origin")


func test_it_follows_its_body_tick_by_tick() -> void:
	var station := _on_rails(&"b5:babylon_5", &"babylon_5")
	var start := station.global_position
	await Ticks.run(3, 0)
	# The state after tick 2 is the body at the start of tick 3.
	assert_almost_eq(station.global_position, _body_at(&"babylon_5", 3), Vector3.ONE * 0.01)
	assert_almost_eq(station.global_position.distance_to(start), 3 * 2764.7 / 60.0, 0.1, "about 46 m a tick")


func test_it_keeps_the_turn_it_was_placed_with() -> void:
	var gate := Content.instantiate(&"b5:jump_gate") as SpaceObject
	gate.rotation_degrees = Vector3(0, 90, 0)
	(gate.get_component(OrbitRails) as OrbitRails).body_id = &"jump_gate"
	system.add_object(gate)
	var turned := gate.global_basis
	await Ticks.run(3, 0)
	assert_almost_eq(gate.global_basis.x, turned.x, Vector3.ONE * 1e-6)
	assert_almost_eq(gate.global_basis.z, turned.z, Vector3.ONE * 1e-6)


func test_a_station_on_rails_is_kinematic_and_moves_at_its_bodys_velocity() -> void:
	var station := _on_rails(&"b5:babylon_5", &"babylon_5") as Ship
	assert_true(station.freeze)
	assert_eq(station.freeze_mode, RigidBody3D.FREEZE_MODE_KINEMATIC)
	var expected := system.ephemeris.velocity_of(&"babylon_5", System.seconds_at(NetworkTime.tick))
	assert_almost_eq(station.motion_velocity(), expected, Vector3.ONE * 1e-6)
	assert_almost_eq(station.motion_velocity().length(), 2764.7, 0.5)


func test_an_object_off_rails_is_left_alone() -> void:
	var gate := Content.instantiate(&"b5:jump_gate") as SpaceObject
	gate.position = Vector3(0, 0, 35000)
	system.add_object(gate)
	await Ticks.run(2, 0)
	assert_false(gate.on_rails())
	assert_almost_eq(gate.global_position, Vector3(0, 0, 35000), Vector3.ONE * 1e-6)


func test_clients_learn_the_body_from_its_state() -> void:
	var server_gate := _on_rails(&"b5:jump_gate", &"jump_gate")
	var state: Variant = (server_gate.get_component(OrbitRails) as OrbitRails).get_state()
	assert_eq(state, &"jump_gate")
	var client_gate := Content.instantiate(&"b5:jump_gate") as SpaceObject
	system.add_object(client_gate)
	(client_gate.get_component(OrbitRails) as OrbitRails).apply_state(state)
	assert_true(client_gate.on_rails())
	assert_almost_eq(client_gate.global_position, server_gate.global_position, Vector3.ONE * 1e-3)


func test_an_unknown_body_is_an_error_and_leaves_it_off_rails() -> void:
	var gate := _on_rails(&"b5:jump_gate", &"no_such_body")
	assert_push_error("no_such_body")
	assert_false(gate.on_rails())


func test_a_system_without_bodies_leaves_it_off_rails() -> void:
	var plain: System = load("res://systems/system_template.tscn").instantiate()
	add_child_autofree(plain)
	var gate := Content.instantiate(&"b5:jump_gate") as SpaceObject
	(gate.get_component(OrbitRails) as OrbitRails).body_id = &"jump_gate"
	plain.add_object(gate)
	assert_push_error("no bodies")
	assert_false(gate.on_rails())


func test_testbox_puts_babylon_5_and_the_gate_on_rails() -> void:
	var scenario := load(Content.path_of(&"b5:testbox")) as Scenario
	assert_eq(ScenarioLoader.validate(scenario, Content.registry), PackedStringArray())
	var registry := ScenarioLoader.build_factions(scenario)
	var ids := WorldIds.new()
	ScenarioLoader.populate(scenario, Content.registry, registry, {&"b5:ran": system}, ids, 1)
	var station := system.get_node_or_null("ships/Babylon 5") as SpaceObject
	var gate := system.get_node_or_null("ships/Babylon 5 Jump Gate") as SpaceObject
	assert_not_null(station)
	assert_not_null(gate)
	if station == null or gate == null:
		return
	assert_true(station.on_rails())
	assert_true(gate.on_rails())
	assert_almost_eq(station.global_position.distance_to(gate.global_position), 50000.0, 5.0)
	var mouth := (gate.get_node("VortexMouth") as Node3D).global_position
	assert_almost_eq(mouth.distance_to(station.global_position), 44546.0, 1000.0, "its mouth faces B5")


func test_docking_speed_is_relative_to_a_station_on_rails() -> void:
	var station := _on_rails(&"b5:babylon_5", &"babylon_5") as Ship
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	system.add_ship(fighter)
	fighter.place(Transform3D(Basis.IDENTITY, station.global_position + Vector3(0, 0, 500)))
	fighter.linear_velocity = station.motion_velocity() + Vector3(0, 0, 5)
	assert_false(DockingPolicy.refusal(station, fighter).begins_with("too fast"),
			"moving with B5: %s" % DockingPolicy.refusal(station, fighter))
	fighter.linear_velocity = Vector3.ZERO  # Stopped in the star's frame: B5 passes at 2.26 km/s.
	assert_string_starts_with(DockingPolicy.refusal(station, fighter), "too fast")


## Babylon 5 on rails launching a fighter from a cobra bay arm (step 2b).
func _launch_from_b5() -> Array:
	var station := _on_rails(&"b5:babylon_5", &"babylon_5") as Ship
	var spawn := station.find_free_spawner()
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	system.add_ship(fighter)
	spawn[0].spawn_ship(fighter)
	return [station, spawn[0], fighter]


func test_the_arm_holds_its_fighter_as_babylon_5_moves_tick_by_tick() -> void:
	var parts := _launch_from_b5()
	var arm: Node = parts[1]
	var fighter: Ship = parts[2]
	await Ticks.run(3, 0, 3)  # Three ticks in one frame, as a busy server runs them.
	assert_true(fighter.freeze, "still held")
	assert_almost_eq(fighter.global_position, arm._spawn_transform().origin, Vector3.ONE * 0.01,
			"on the arm, not left where B5 was (it moves 37.6 m a tick)")


func test_a_fighter_leaves_the_arm_with_babylon_5s_velocity() -> void:
	var parts := _launch_from_b5()
	var station: Ship = parts[0]
	var arm: Node = parts[1]
	var fighter: Ship = parts[2]
	arm.update_to(float(arm.deploy_start_tick + arm.deploy_ticks() + 1))
	assert_false(fighter.freeze, "let go")
	var relative := fighter.linear_velocity - station.motion_velocity()
	assert_almost_eq(relative.length(), 30.0, 1e-3, "30 m/s off the arm, relative to B5")
	assert_almost_eq(fighter.linear_velocity.length(), 2764.7, 31.0, "moving with B5")


func test_on_the_pilots_client_rails_run_at_the_predicted_tick() -> void:
	# Its ship is predicted 7 ticks ahead of its own tick (PredictionClock), so
	# B5 goes there too: at its own tick it was 7 x 37.6 m away from the ship.
	var clock := PredictionClock.new()
	clock.tick_for(0)
	clock.observe(7)
	for t in range(1, 101):
		clock.tick_for(t)  # Eased in: 7 ticks ahead now.
	var gate := Content.instantiate(&"b5:jump_gate") as SpaceObject
	var rails := gate.get_component(OrbitRails) as OrbitRails
	rails.body_id = &"jump_gate"
	rails.prediction_clock_override = clock
	system.add_object(gate)
	assert_almost_eq(gate.global_position, _body_at(&"jump_gate", NetworkTime.tick + 7), Vector3.ONE * 1e-3)
	rails._on_tick(Ticks.DT, 40)
	assert_almost_eq(gate.global_position, _body_at(&"jump_gate", 41 + 7), Vector3.ONE * 1e-3)
	assert_almost_eq(rails.velocity(), system.ephemeris.velocity_of(&"jump_gate",
			System.seconds_at(NetworkTime.tick + 7)), Vector3.ONE * 1e-6)


func test_the_pilots_client_holds_its_ship_with_babylon_5_tick_by_tick() -> void:
	# The pilot's client holds its own frozen ship on its arm until the server's
	# release. Placed only once a frame, it fell behind B5 by the ticks that
	# frame ran (37.6 m each): its hold was captured that far behind, and a
	# release arriving after a frame's ticks found it there: a 145 m correction
	# at every launch in a lag run.
	var clock := PredictionClock.new()  # Our ship runs 7 ticks ahead here.
	clock.tick_for(0)
	clock.observe(7)
	for t in range(1, 101):
		clock.tick_for(t)
	var station := Content.instantiate(&"b5:babylon_5") as Ship
	var rails := station.get_component(OrbitRails) as OrbitRails
	rails.body_id = &"babylon_5"
	rails.prediction_clock_override = clock
	system.add_station(station)
	var arm = station.find_free_spawner()[0]
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	system.add_ship(fighter)
	fighter.prediction_forced = true  # The pilot's own client.
	fighter.freeze = true  # As the server's first frozen state left it.
	arm.set_process(false)  # This test runs its frames' update_to itself.
	# B5's cylinder, which carries the arm, turns by the real time in each frame
	# drawn (NetworkTime.tick_factor): up to 0.7 m at the arm between the two
	# measurements here. Kept still, only B5's own movement is measured.
	(station.get_node("rotation") as RotatingSection).set_process(false)
	arm._deploy(1000, String(fighter.name))
	var end: float = 1000.0 + arm.deploy_ticks()
	arm.update_to(end - 0.01)  # The swing's last frame puts it on the arm.
	var on_arm := station.global_transform.affine_inverse() * fighter.global_position
	await Ticks.run(2, NetworkTime.tick, 2)  # A frame's ticks: B5 moves 75 m.
	assert_almost_eq(station.global_transform.affine_inverse() * fighter.global_position, on_arm,
			Vector3.ONE * 0.5, "moved with B5 in its ticks")
	arm.update_to(end + 1.0)  # That frame's _process, after its swing.
	await Ticks.run(2, NetworkTime.tick + 2, 2)
	assert_almost_eq(station.global_transform.affine_inverse() * fighter.global_position, on_arm,
			Vector3.ONE * 0.5, "and while held after its swing")
	assert_true(fighter.held_by_local_arm)

## A gate's vortex rides its gate's body a fixed offset away (owner,
## 2026-12-07): the offset reaches clients in its state.
func test_it_can_ride_a_fixed_offset_from_its_body() -> void:
	var point := Content.instantiate(&"b5:jump_point") as SpaceObject
	var rails := point.get_component(OrbitRails) as OrbitRails
	assert_not_null(rails, "a jump point can ride rails")
	if rails == null:
		point.free()
		return
	rails.body_id = &"jump_gate"
	rails.offset = Vector3(0, 0, -400)
	system.add_object(point)
	await Ticks.run(3, 0)
	assert_almost_eq(point.global_position, _body_at(&"jump_gate", 3) + Vector3(0, 0, -400), Vector3.ONE * 0.01)
	var copy := OrbitRails.new()
	copy.apply_state(rails.get_state())
	assert_eq(copy.body_id, &"jump_gate")
	assert_eq(copy.offset, Vector3(0, 0, -400))
	copy.free()



# Bumping a station on rails (bug 2026-12-07: flung off at 1.35 km/s) ---------

func test_its_hull_bodies_are_kinematic_too() -> void:
	var b5 := _on_rails(&"b5:babylon_5", &"babylon_5")
	var hull := OrbitRails.hull_of(b5)
	assert_gt(hull.size(), 0, "B5's sections hold its collision")
	for body in hull:
		assert_eq(PhysicsServer3D.body_get_mode(body.get_rid()), PhysicsServer3D.BODY_MODE_KINEMATIC, str(body.get_path()))


func test_a_fighter_bumping_b5_on_rails_leaves_at_about_its_own_speed() -> void:
	var b5 := _on_rails(&"b5:babylon_5", &"babylon_5") as Ship
	await Ticks.run(1, 0)
	var up := b5.global_basis.y
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(fighter)
	# The main cylinder's hull is about 600 m out: it touches at about tick 60.
	fighter.place(Transform3D(Basis(), b5.global_position + up * 700))
	fighter.linear_velocity = b5.motion_velocity() - up * 100  # 100 m/s at it.
	var fastest := 0.0
	for tick in range(1, 121):
		await Ticks.run(1, tick)
		fastest = maxf(fastest, (fighter.linear_velocity - b5.motion_velocity()).length())
	assert_lt(fighter.global_position.distance_to(b5.global_position), 650.0, "it reached the hull")
	assert_lt(fastest, 110.0, "no faster than its own 100 m/s relative to B5 (was 232; 1,353 seen)")


# Its velocity is worked out once a tick, however many ships ask (2026-12-26) --

func test_its_velocity_is_always_the_one_for_the_tick_asked() -> void:
	var station := _on_rails(&"b5:babylon_5", &"babylon_5") as Ship
	var rails := station.get_component(OrbitRails) as OrbitRails
	var fresh := Ephemeris.new(system.ephemeris.system)
	for tick: float in [0.0, 0.0, 500.0, 500.25, 500.0, 90000.0, 0.0]:
		assert_eq(rails.velocity_at(tick), fresh.velocity_of(&"babylon_5", System.seconds_at(tick)), "tick %s" % tick)
		assert_eq(rails.velocity_at(tick), fresh.velocity_of(&"babylon_5", System.seconds_at(tick)), "and again")


## On a client the clock's offset eases between ticks: the same tick, another moment.
func test_its_velocity_follows_the_clients_clock_within_a_tick() -> void:
	var station := _on_rails(&"b5:babylon_5", &"babylon_5") as Ship
	var rails := station.get_component(OrbitRails) as OrbitRails
	var clock := PredictionClock.new()
	rails.prediction_clock_override = clock
	for offset: float in [0.0, 7.0, 7.5, 0.0]:
		clock._offset = offset
		assert_eq(station.motion_velocity(), system.ephemeris.velocity_of(&"babylon_5",
				System.seconds_at(NetworkTime.tick + offset)), "offset %s" % offset)


func test_its_velocity_is_its_new_bodys_once_it_rides_another() -> void:
	var station := _on_rails(&"b5:babylon_5", &"babylon_5") as Ship
	var rails := station.get_component(OrbitRails) as OrbitRails
	var before := rails.velocity_at(100)
	rails.apply_state(&"epsilon_iii")
	assert_eq(rails.velocity_at(100), system.ephemeris.velocity_of(&"epsilon_iii", System.seconds_at(100)))
	assert_ne(rails.velocity_at(100), before)


## Another system's body of the same name moves its own way, even asked for the same tick.
func test_its_velocity_is_the_new_systems_once_it_has_moved_there() -> void:
	var station := _on_rails(&"b5:babylon_5", &"babylon_5") as Ship
	var rails := station.get_component(OrbitRails) as OrbitRails
	var before := rails.velocity_at(100)
	var faster := system.ephemeris.system.duplicate(true) as CelestialSystem
	faster.find(&"babylon_5").time_scale *= 2.0
	var other: System = preload("res://systems/system_template.tscn").instantiate()
	add_child_autofree(other)
	other.ephemeris = Ephemeris.new(faster)
	station.get_parent().remove_child(station)
	# Not under its "ships", which its spawner watches: that waits for a ready a moved node doesn't
	# give again, and the engine then reports an error in whichever test runs next.
	other.add_child(station)
	assert_true(rails.is_active(), "riding there")
	assert_eq(rails.velocity_at(100), other.ephemeris.velocity_of(&"babylon_5", System.seconds_at(100)))
	assert_ne(rails.velocity_at(100), before)
