extends GutTest
## Area overlaps at Sol's distance, the same server queries as test_far_areas.gd (a
## carrier's bays: docking, deck control's _occupied, the Hyperion's launch check) but
## where the broadphase is coarsest: Jupiter is 5.2 AU (7.8e11 m) from the Sun, the zone's
## origin, so a single-precision float is about 65 km wide there (16 km at Ran). Jolt's
## broadphase box rounds outward, so it can only over-pair and the exact overlap test after
## it decides: these tests keep that true. The ships are at the Sol gate, by Io.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System
var ea: Faction
var aircrew: Faction
var far: Vector3  ## Where the Sol gate is at t = 0, in the zone.


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	aircrew = galaxy.factions.create("Aircrew", true, false, ea)
	system = Content.instantiate(&"b5:sol_system") as System
	galaxy.zones.add_system(system)
	var bodies := load(Content.path_of(&"b5:sol")) as CelestialSystem
	far = Ephemeris.new(bodies).position_of(&"jump_gate", 0.0)


func _hyperion(at: Vector3) -> Ship:
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = ea.faction_id
	carrier.place(Transform3D(Basis(), at))
	return carrier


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


func _aboard(carrier: Ship, pilot_id: int) -> bool:
	return carrier.get_crew().any(func(c: Character) -> bool:
		return c.pilot_id == pilot_id and not c.is_queued_for_deletion())


## Holds [param ship] where it is, as a dynamic-layer body (kinematic, not static).
func _hold(ship: Ship) -> void:
	ship.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	ship.freeze = true


func test_the_test_is_really_at_sols_distance() -> void:
	assert_gt(far.length(), 7.0e11, "the Sol gate is about 5.2 AU from the Sun")


func test_at_sol_a_fighter_in_a_hyperions_bay_overlaps_that_bay_only() -> void:
	var hyperion := _hyperion(far)
	var fighter := _fighter(_shape(_bay(hyperion, "Bay2")).global_position)
	_hold(fighter)
	await Ticks.run(3)
	assert_gt(fighter.global_position.length(), 7.0e11, "the fighter is far out")
	assert_has(_bay(hyperion, "Bay2").get_overlapping_bodies(), fighter, "in its bay")
	assert_does_not_have(_bay(hyperion, "Bay1").get_overlapping_bodies(), fighter, "not the bay behind")
	assert_does_not_have(_bay(hyperion, "Bay3").get_overlapping_bodies(), fighter, "not the bay ahead")


func test_at_sol_a_fighter_beside_a_bay_does_not_overlap_it() -> void:
	# 60 m to the side of Bay2's box (28 m wide): out, by far less than a float's 65 km.
	var hyperion := _hyperion(far)
	var fighter := _fighter(_shape(_bay(hyperion, "Bay2")).global_position + Vector3(60, 0, 0))
	_hold(fighter)
	await Ticks.run(3)
	for bay in hyperion.deck.lanes():
		assert_does_not_have(bay.get_overlapping_bodies(), fighter, bay.name)


func test_at_sol_launches_skip_the_occupied_bay() -> void:
	var hyperion := _hyperion(far)
	var fighter := _fighter(_shape(_bay(hyperion, "Bay1")).global_position)
	_hold(fighter)
	await Ticks.run(3)
	var spawner := hyperion.get_node("Spawner")
	for _i in 3:
		var found: Array = spawner.find_free_spawner()
		assert_false(found.is_empty(), "two bays are free")
		if not found.is_empty():
			assert_ne(spawner._launch_bay, _bay(hyperion, "Bay1"), "never the occupied bay")


func test_at_sol_deck_control_sees_a_ship_in_a_bay() -> void:
	var hyperion := _hyperion(far)
	var fighter := _fighter(_shape(_bay(hyperion, "Bay3")).global_position)
	_hold(fighter)
	await Ticks.run(3)
	assert_true(hyperion.deck._occupied(_bay(hyperion, "Bay3")), "a ship inside")
	assert_false(hyperion.deck._occupied(_bay(hyperion, "Bay2")), "the next bay is empty")


func test_at_sol_flying_slowly_into_a_hyperions_bay_docks() -> void:
	var hyperion := _hyperion(far)
	var fighter := _fighter(far + Vector3(0, 0, 3000))
	var pilot: int = fighter.get_crew()[0].pilot_id
	var lane := hyperion.deck.request_dock(fighter)
	assert_not_null(lane)
	fighter.place(Transform3D(Basis(), _shape(lane).global_position))
	fighter.linear_velocity = Vector3(0, 0, 2.0)
	await Ticks.run(20)
	assert_true(_aboard(hyperion, pilot), "docked: its pilot is aboard")
