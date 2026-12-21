extends GutTest
## Area overlaps far from the zone origin. Jolt's broadphase works in single
## precision even in this double build: at Babylon 5's 1.58e11 m from Ran's
## star there are about 16 km between floats, and slanted rays missed hulls
## there (HullProbe). These are the server's area queries in a system zone:
## a carrier's bays (docking, deck control's _occupied, the Hyperion's launch
## check), with a Hyperion at rest at B5's distance, and with B5 itself on its
## rails in Ran, moving at 2.26 km/s.

const Ticks := preload("res://tests/unit/ticks.gd")

## Beside Babylon 5 in Ran (the zone's origin is the star).
const FAR := Vector3(158307547400.6, 0, -600)

var galaxy: Galaxy
var system: System
var ea: Faction
var aircrew: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	aircrew = galaxy.factions.create("Aircrew", true, false, ea)
	system = Content.instantiate(&"b5:ran") as System
	galaxy.zones.add_system(system)


func _hyperion(at: Vector3) -> Ship:
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = ea.faction_id
	carrier.place(Transform3D(Basis(), at))
	return carrier


## Babylon 5 on its rails in Ran, as the scenarios put it.
func _babylon_5() -> Ship:
	var b5: Ship = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	(b5.get_component(OrbitRails) as OrbitRails).body_id = &"babylon_5"
	system.add_station(b5)
	b5.faction_id = ea.faction_id
	return b5


func _fighter(at: Vector3, velocity := Vector3.ZERO) -> Ship:
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = aircrew.faction_id
	fighter.spawn_crew(Character.pilot_data("Alpha %d" % fighter.ship_id, aircrew.faction_id, 0,
			galaxy.ids.next_pilot()))
	fighter.place(Transform3D(Basis(), at))
	fighter.linear_velocity = velocity
	return fighter


func _shape(area: Area3D) -> CollisionShape3D:
	return area.get_child(0) as CollisionShape3D


func _bay(carrier: Ship, bay_name: String) -> Area3D:
	return carrier.get_node("Spawner/" + bay_name) as Area3D


## Whether [param pilot_id] came aboard [param carrier] (docked, not merely freed).
func _aboard(carrier: Ship, pilot_id: int) -> bool:
	return carrier.get_crew().any(func(c: Character) -> bool:
		return c.pilot_id == pilot_id and not c.is_queued_for_deletion())


## Holds [param ship] where it is, as a dynamic-layer body (kinematic, not static).
func _hold(ship: Ship) -> void:
	ship.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	ship.freeze = true


## Checks the test really is far out, and (for B5) really moving.
func _assert_far(node: Node3D, speed := 0.0, what := "") -> void:
	assert_gt(node.global_position.length(), 1.5e11, "%s is far out" % what)
	if speed > 0.0:
		assert_almost_eq((node as Ship).motion_velocity().length(), speed, 1.0, "%s moves" % what)


# The Hyperion's three bays, 30 m apart, at rest far out ----------------------

func test_far_out_a_fighter_in_a_hyperions_bay_overlaps_that_bay_only() -> void:
	var hyperion := _hyperion(FAR)
	var fighter := _fighter(_shape(_bay(hyperion, "Bay2")).global_position)
	_hold(fighter)
	await Ticks.run(3)
	_assert_far(fighter, 0.0, "the fighter")
	assert_has(_bay(hyperion, "Bay2").get_overlapping_bodies(), fighter, "in its bay")
	assert_does_not_have(_bay(hyperion, "Bay1").get_overlapping_bodies(), fighter, "not the bay behind")
	assert_does_not_have(_bay(hyperion, "Bay3").get_overlapping_bodies(), fighter, "not the bay ahead")


func test_far_out_a_fighter_beside_a_bay_does_not_overlap_it() -> void:
	# 60 m to the side of Bay2's box (28 m wide): out, by far less than a float's 16 km.
	var hyperion := _hyperion(FAR)
	var fighter := _fighter(_shape(_bay(hyperion, "Bay2")).global_position + Vector3(60, 0, 0))
	_hold(fighter)
	await Ticks.run(3)
	for bay in hyperion.deck.lanes():
		assert_does_not_have(bay.get_overlapping_bodies(), fighter, bay.name)


func test_far_out_launches_skip_the_occupied_bay() -> void:
	var hyperion := _hyperion(FAR)
	var fighter := _fighter(_shape(_bay(hyperion, "Bay1")).global_position)
	_hold(fighter)
	await Ticks.run(3)
	var spawner := hyperion.get_node("Spawner")
	for _i in 3:
		var found: Array = spawner.find_free_spawner()
		assert_false(found.is_empty(), "two bays are free")
		if not found.is_empty():
			assert_ne(spawner._launch_bay, _bay(hyperion, "Bay1"), "never the occupied bay")


func test_far_out_deck_control_sees_a_ship_in_a_bay() -> void:
	var hyperion := _hyperion(FAR)
	var fighter := _fighter(_shape(_bay(hyperion, "Bay3")).global_position)
	_hold(fighter)
	await Ticks.run(3)
	assert_true(hyperion.deck._occupied(_bay(hyperion, "Bay3")), "a ship inside")
	assert_false(hyperion.deck._occupied(_bay(hyperion, "Bay2")), "the next bay is empty")


func test_far_out_flying_slowly_into_a_hyperions_bay_docks() -> void:
	var hyperion := _hyperion(FAR)
	var fighter := _fighter(FAR + Vector3(0, 0, 3000))
	var pilot: int = fighter.get_crew()[0].pilot_id
	var lane := hyperion.deck.request_dock(fighter)
	assert_not_null(lane)
	fighter.place(Transform3D(Basis(), _shape(lane).global_position))
	fighter.linear_velocity = Vector3(0, 0, 2.0)
	await Ticks.run(20)
	assert_true(_aboard(hyperion, pilot), "docked: its pilot is aboard")
	Ticks.excuse_jolt_job_pool(get_errors())  # Known issue, zones/CLAUDE.md.


# Babylon 5 on its rails, 2.26 km/s, its bay on the turning section ----------

func test_beside_b5_on_rails_a_fighter_moving_with_it_docks() -> void:
	var b5 := _babylon_5()
	await Ticks.run(1)
	_assert_far(b5, 2764.7, "B5")
	var bay: Area3D = b5.deck.lanes()[0]
	var fighter := _fighter(b5.global_position + Vector3(0, 0, 20000), b5.motion_velocity())
	var pilot: int = fighter.get_crew()[0].pilot_id
	# One of B5's own Starfuries, out: its cobra bays start full and turn
	# visitors away (hangars #44).
	var cobra := b5.get_component(ShipStorage) as ShipStorage
	cobra.take(cobra.stored()[0])
	cobra.launched(fighter)
	assert_eq(b5.deck.request_dock(fighter), bay, "cleared for the main bay")
	fighter.place(Transform3D(Basis(), _shape(bay).global_position))
	fighter.linear_velocity = b5.motion_velocity()
	await Ticks.run(20, 1)
	assert_true(_aboard(b5, pilot), "docked while both move at 2.26 km/s")
	Ticks.excuse_jolt_job_pool(get_errors())  # Known issue, zones/CLAUDE.md.


func test_beside_b5_on_rails_a_fighter_keeping_station_is_inside_the_bay() -> void:
	var b5 := _babylon_5()
	await Ticks.run(1)
	_assert_far(b5, 2764.7, "B5")
	var bay: Area3D = b5.deck.lanes()[0]
	var fighter := _fighter(_shape(bay).global_position, b5.motion_velocity())
	await Ticks.run(10, 1)
	assert_true(bay.overlaps_body(fighter), "still inside after 10 ticks (B5 moved 376 m)")
	assert_true(b5.deck._occupied(bay))
	Ticks.excuse_jolt_job_pool(get_errors())  # Known issue, zones/CLAUDE.md.


func test_beside_b5_on_rails_a_fighter_60_m_off_the_bay_is_not_inside() -> void:
	var b5 := _babylon_5()
	await Ticks.run(1)
	_assert_far(b5, 2764.7, "B5")
	var bay: Area3D = b5.deck.lanes()[0]
	# The bay's box is 2.8 x 17.7 x 53.8 m: 60 m off along each of its axes.
	for axis in 3:
		var aside: Vector3 = _shape(bay).global_basis[axis].normalized() * 60.0
		var fighter := _fighter(_shape(bay).global_position + aside, b5.motion_velocity())
		await Ticks.run(10, 1 + 10 * axis)
		assert_false(bay.overlaps_body(fighter), "60 m off along axis %d" % axis)
		assert_does_not_have(bay.get_overlapping_bodies(), fighter, "axis %d" % axis)
		fighter.free()
	Ticks.excuse_jolt_job_pool(get_errors())  # Known issue, zones/CLAUDE.md.
