extends GutTest
## The Earth Alliance trade station: its section turns, its hull is solid with
## the hangar open, fighters launch and dock, capitals dock on both sides, and
## it stands by the gate at Io with its own crew and pilots.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System
var ea: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	system = Content.instantiate(&"b5:sol_system") as System
	galaxy.zones.add_system(system)


func _station(body := &"io_station") -> Ship:
	var station: Ship = Content.instantiate(&"b5:ea_trade_station")
	station.ship_id = galaxy.ids.next_ship()
	(station.get_component(OrbitRails) as OrbitRails).body_id = body
	system.add_station(station)
	station.faction_id = ea.faction_id
	return station


func test_its_section_turns_with_its_hull() -> void:
	var station := _station(&"")
	await Ticks.run(5, 100)
	var section := station.get_node("rotation") as RotatingSection
	assert_not_null(section, "the script runs on a plain Node3D")
	if section == null:
		return
	var hull := section.find_children("*", "PhysicsBody3D", true, false)
	assert_eq(hull.size(), 1)
	var spin: Vector3 = PhysicsServer3D.body_get_state(hull[0].get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
	assert_almost_eq(spin.length(), absf(section.rpm) * TAU / 60.0, 1e-4)


func test_its_hull_is_solid_and_its_hangar_open() -> void:
	var station := _station(&"")
	await Ticks.run(3)
	var space := system.find_world_3d().direct_space_state
	# Into the hangar mouth: nothing until the back wall.
	var inside := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 0, -900), Vector3(0, 0, -215)))
	assert_eq(inside, {}, "the hangar is open")
	var wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(0, 0, -900), Vector3(0, 0, 500)))
	assert_false(wall.is_empty(), "and has a back wall")


func test_a_fighter_docks_in_its_bay() -> void:
	var station := _station()
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = ea.faction_id
	fighter.spawn_crew(Character.pilot_data("Io 1", ea.faction_id, 0, galaxy.ids.next_pilot()))
	var bay := station.deck.lanes()[0]
	fighter.place(Transform3D(station.global_basis.orthonormalized(), (bay.get_child(0) as Node3D).global_position))
	fighter.linear_velocity = station.motion_velocity()
	station.deck.request_dock(fighter)
	await Ticks.run(40)
	assert_true(not is_instance_valid(fighter) or fighter.is_queued_for_deletion(), "docked")
	assert_eq(station.get_crew().size(), 1)


func test_capitals_dock_on_both_sides_at_once() -> void:
	var station := _station()
	var ships: Array[Ship] = []
	for area in station.deck.capital_docks():
		var dock := area as CapitalDock
		var ship: Ship = Content.instantiate(&"b5:hyperion")
		ship.ship_id = galaxy.ids.next_ship()
		system.add_ship(ship)
		ship.faction_id = ea.faction_id
		var facing := Basis(dock.global_basis.orthonormalized().y, PI) * dock.global_basis.orthonormalized()
		var port := ship.global_transform.affine_inverse() * ship.docking.global_position
		ship.place(Transform3D(facing, dock.global_position + dock.out() * 30.0 - facing * port))
		ship.linear_velocity = station.motion_velocity()
		station.deck.request_dock(ship)
		ships.append(ship)
	assert_eq(ships.size(), 2)
	await Ticks.run(400, 0, 4)
	for ship in ships:
		assert_true(ship.is_docked())
		assert_almost_eq(ship.global_position.distance_to(station.global_position), ships[0].global_position.distance_to(station.global_position), 1.0)


func test_the_sandbox_and_testbox_have_it_by_the_gate_at_io() -> void:
	for id in ["sandbox", "testbox"]:
		var scenario: Scenario = load("res://content/scenarios/%s.tres" % id)
		assert_eq(ScenarioLoader.validate(scenario, Content.registry), PackedStringArray())
		var found := scenario.ships.filter(func(e: ScenarioShip) -> bool:
			return e.content_id == &"b5:ea_trade_station" and e.rails_body == &"io_station")
		assert_eq(found.size(), 1, id)
		if found.is_empty():
			continue
		var entry: ScenarioShip = found[0]
		assert_eq(entry.crew.filter(func(c: ScenarioCrew) -> bool: return c.wing != "").size(), 6,
				"three fighter pilots, three for the shuttles (#63)")
		assert_eq(entry.crew.filter(func(c: ScenarioCrew) -> bool: return not c.console.is_empty()).size(), 2)
		var bodies := load("res://systems/sol/sol.tres") as CelestialSystem
		var ephemeris := Ephemeris.new(bodies)
		var at: Vector3 = ephemeris.position_of(&"io_station", 0.0)
		var gate: Vector3 = ephemeris.position_of(&"jump_gate", 0.0)
		assert_almost_eq(at.distance_to(gate), 50000.0, 1.0)
		var nose := Basis.from_euler(entry.rotation_degrees * PI / 180.0) * Vector3.FORWARD
		assert_almost_eq(rad_to_deg(nose.angle_to(gate - at)), 20.0, 0.1, "to the gate, turned 20 degrees")


## Ships came out in the middle of the station, inside its hull, and hung there
## (found 2026-12-23, #63): the bay's node was at the station's centre, its box at the opening.
func test_ships_launch_from_the_bay_not_the_stations_middle() -> void:
	var station: Ship = Content.instantiate(&"b5:ea_trade_station")
	add_child_autofree(station)
	for bay in DockingPolicy.bays_of(station):
		for shape: CollisionShape3D in bay.find_children("*", "CollisionShape3D", false):
			assert_lt(bay.position.distance_to(bay.transform * shape.position), 5.0,
					"%s's node, where a ship is placed, is in its box" % bay.name)
	var bay := DockingPolicy.bays_of(station)[0]
	assert_almost_eq(bay.position.z, -238.425, 0.01, "at the opening")
	assert_almost_eq((bay.global_transform * (bay.get_node("ApproachFront") as Node3D).position).z, -800.0, 0.01)
