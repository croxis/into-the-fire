extends GutTest
## A fighter launched from a carrier beside Babylon 5 leaves at the carrier's
## velocity, 2,257 m/s in Ran's frame (frame run, 2026-12-09: one from the
## Hyperion was stopped dead in the zone frame and drifted 116 km off B5 in a
## minute). The Hyperion's hull is StaticBody3Ds under its moving body: in Jolt
## a static body has no velocity and Godot sends it its new place only at the
## next physics frame, so the launching fighter swept 37.6 m a tick into a
## standing hull and was stopped.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var ea: Faction
var system: System


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	system = Content.instantiate(&"b5:ran") as System
	galaxy.zones.add_system(system)


func _b5_position(tick: int) -> Vector3:
	return system.ephemeris.position_of(&"babylon_5", System.seconds_at(tick))


func _b5_velocity(tick: int) -> Vector3:
	return system.ephemeris.velocity_of(&"babylon_5", System.seconds_at(tick))


## The Hyperion 5 km from Babylon 5 at tick [param tick], moving with it.
func _hyperion(tick: int) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:hyperion")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = ea.faction_id
	ship.place(Transform3D(Basis(), _b5_position(tick) + Vector3(5000, 0, 0)))
	ship.linear_velocity = _b5_velocity(tick)
	return ship


func _launch(carrier: Ship) -> Ship:
	var pilot := carrier.spawn_crew(Character.pilot_data("A", ea.faction_id, 0, galaxy.ids.next_pilot()))
	assert_eq(ShipLaunch.launch(carrier, pilot, galaxy.ids), "")
	return system.get_ships().filter(func(s: Ship) -> bool: return s != carrier)[0]


func test_a_fighter_launched_beside_babylon_5_keeps_the_carriers_velocity() -> void:
	var hyperion := _hyperion(1)
	await Ticks.run(2, 1)
	var fighter := _launch(hyperion)
	await get_tree().physics_frame  # A player's launch RPC arrives between ticks.
	var offset := fighter.global_position - _b5_position(3)
	await Ticks.run(10, 3)
	assert_almost_eq(fighter.linear_velocity, _b5_velocity(13), Vector3.ONE * 1.0,
			"moving with B5 and the carrier, not stopped by the carrier's hull")
	assert_almost_eq(fighter.global_position - _b5_position(13), offset, Vector3.ONE * 2.0,
			"still in its bay beside B5 after 10 ticks (it would have moved 376 m)")


func test_a_launch_during_a_tick_starts_in_the_bay() -> void:
	# The deck's launch queue and NPC orders launch on ticks: a step can come
	# before the next physics frame, which would put the ship back where it
	# entered the zone (its origin, 1.6e11 m from B5) unless it is placed in Jolt.
	var hyperion := _hyperion(1)
	await Ticks.run(2, 1)
	var fighter := _launch(hyperion)
	await Ticks.run(1, 3)
	assert_lt(fighter.global_position.distance_to(hyperion.global_position), 1000.0,
			"in the Hyperion's bay")


func test_the_hull_moves_with_the_carrier_through_the_step() -> void:
	var hyperion := _hyperion(1)
	await Ticks.run(2, 1)
	var hull := OrbitRails.hull_of(hyperion)
	assert_gt(hull.size(), 0, "the Hyperion's hull is bodies below it")
	for body in hull:
		assert_eq(PhysicsServer3D.body_get_mode(body.get_rid()), PhysicsServer3D.BODY_MODE_KINEMATIC,
				"%s moves in the step" % body.get_parent().name)
		var on_carrier := hyperion.global_transform.affine_inverse() \
				* (PhysicsServer3D.body_get_state(body.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM) as Transform3D)
		assert_almost_eq(on_carrier.origin, hyperion.global_transform.affine_inverse() * body.global_position,
				Vector3.ONE * 0.01, "%s is on the carrier in Jolt after the step" % body.get_parent().name)
		if not is_passing():
			return
