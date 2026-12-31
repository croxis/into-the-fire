extends GutTest
## The Centauri trade station (for Ragesh III, whose system isn't built yet):
## its settings, its two small-craft hangars, its hull, its two capital docks
## and the Centauri sensor suites.

const Ticks := preload("res://tests/unit/ticks.gd")
const STATION := &"b5:centauri_trade_station"

var galaxy: Galaxy
var system: System
var centauri: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	centauri = galaxy.factions.create("Centauri")
	system = Content.instantiate(&"b5:sol_system") as System
	galaxy.zones.add_system(system)


func _station() -> Ship:
	var station: Ship = Content.instantiate(STATION)
	station.ship_id = galaxy.ids.next_ship()
	system.add_station(station)
	station.faction_id = centauri.faction_id
	return station


func test_it_is_a_station_with_services_and_no_fighters() -> void:
	var station := _station()
	assert_true(station.is_station)
	assert_eq(station.ship_class, "Centauri Trade Station")
	assert_eq(station.max_health, 10000)
	assert_eq(station.get_node("Crew").max_crew, 3000)
	var consoles := station.get_node("Consoles").get_children().map(func(c: Node) -> String: return c.name)
	assert_eq(consoles, ["StationCommand", "ReadyRoom", "DeckControl", "Trade"])
	for part in ["Market", "Production", "ShipStorage", "CargoDesk", "OrbitRails"]:
		assert_true(station.has_node(part), part)
	assert_gt(station.get_node("CargoHold").capacity_m3, 0.0)
	assert_eq(PatrolRoute.routes_of(station).size(), 1)
	assert_not_null(station.get_node_or_null(station.camera_path) as Camera3D)


func test_centauri_sensors_are_half_as_sensitive_again_as_earths() -> void:
	var suites := {
		"centauri_station_suite": [30.0, 30.0, 1.5, 1.5, 0.0],
		"centauri_capital_suite": [15.0, 7.5, 1.5, 1.5, 0.375],
		"centauri_shuttle_sensor": [150.0, 150.0, 150.0, 1.5, 0.0],
	}
	for suite: String in suites:
		var sensor := load("res://ship_systems/sensors/%s.tres" % suite) as Sensor
		assert_eq([sensor.em_sensitive, sensor.neutrino_sensitive, sensor.gravametric_sensitive,
				sensor.tachyon_sensitive, sensor.leak_sensitive], suites[suite], suite)
	assert_eq(_station().sensor.name, "Centauri station sensor suite")


func test_its_bay_nodes_are_in_their_boxes() -> void:
	var station := _station()
	var bays := DockingPolicy.bays_of(station)
	assert_eq(bays.size(), 2)
	for bay in bays:
		for shape: CollisionShape3D in bay.find_children("*", "CollisionShape3D", false):
			assert_lt(shape.position.length(), 1.0, "a ship is placed at %s's node" % bay.name)
		assert_eq(bay.find_children("Approach*", "Marker3D", false).size(), 1)


func test_its_hull_is_solid_and_its_hangars_open() -> void:
	var station := _station()
	await Ticks.run(3)
	var space := system.find_world_3d().direct_space_state
	for bay in DockingPolicy.bays_of(station):
		var at := bay.global_position
		var mouth := Vector3(at.x, at.y, -900.0)
		assert_eq(space.intersect_ray(PhysicsRayQueryParameters3D.create(mouth, at)), {}, "%s is open" % bay.name)
		assert_false(space.intersect_ray(PhysicsRayQueryParameters3D.create(mouth, Vector3(at.x, at.y, 500.0))).is_empty(),
				"%s has a back wall" % bay.name)


func test_fighters_dock_in_both_hangars() -> void:
	var station := _station()
	for bay in DockingPolicy.bays_of(station):
		var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
		fighter.ship_id = galaxy.ids.next_ship()
		system.add_ship(fighter)
		fighter.faction_id = centauri.faction_id
		fighter.spawn_crew(Character.pilot_data("Ragesh", centauri.faction_id, 0, galaxy.ids.next_pilot()))
		fighter.place(Transform3D(station.global_basis.orthonormalized(), bay.global_position))
		fighter.linear_velocity = station.motion_velocity()
		station.deck.request_dock(fighter)
	await Ticks.run(40)
	assert_eq(station.get_crew().size(), 2)


func test_capitals_dock_on_its_two_sides_at_once() -> void:
	var station := _station()
	var docks := station.deck.capital_docks()
	assert_eq(docks.size(), 2)
	var ways := docks.map(func(d: Area3D) -> float: return (d as CapitalDock).out().x)
	ways.sort()
	assert_almost_eq(ways[0], -1.0, 0.001)
	assert_almost_eq(ways[1], 1.0, 0.001)
	var ships: Array[Ship] = []
	for area in docks:
		var dock := area as CapitalDock
		var ship: Ship = Content.instantiate(&"b5:hyperion")
		ship.ship_id = galaxy.ids.next_ship()
		system.add_ship(ship)
		ship.faction_id = centauri.faction_id
		var facing := Basis(dock.global_basis.orthonormalized().y, PI) * dock.global_basis.orthonormalized()
		var port := ship.global_transform.affine_inverse() * ship.docking.global_position
		ship.place(Transform3D(facing, dock.global_position + dock.out() * 30.0 - facing * port))
		ship.linear_velocity = station.motion_velocity()
		station.deck.request_dock(ship)
		ships.append(ship)
	await Ticks.run(400, 0, 4)
	for ship in ships:
		assert_true(ship.is_docked())


func test_its_guide_lights_show_the_glow_and_never_blink() -> void:
	var lights := _station().get_node("GuideLights").get_children()
	assert_eq(lights.size(), 11)
	for light: MeshInstance3D in lights:
		var material := (light.mesh as QuadMesh).material as StandardMaterial3D
		assert_true(material.albedo_texture is Texture2D, light.name)
		assert_null(light.get_script(), "steady")


func test_a_docked_fighter_launches_out_of_its_hangar() -> void:
	var station := _station()
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = centauri.faction_id
	fighter.spawn_crew(Character.pilot_data("Ragesh", centauri.faction_id, 0, galaxy.ids.next_pilot()))
	var bay := station.deck.lanes()[0]
	fighter.place(Transform3D(station.global_basis.orthonormalized(), bay.global_position))
	station.deck.request_dock(fighter)
	await Ticks.run(40)
	assert_eq(ShipLaunch.launch(station, station.get_crew()[0], galaxy.ids), "")
	await Ticks.run(1500, 0, 4)
	var out: Array = system.get_node("ships").get_children().filter(
			func(s: Node) -> bool: return s != station and not s.is_queued_for_deletion())
	assert_eq(out.size(), 1)
	assert_lt((out[0] as Ship).global_position.z, -620.0, "clear of the mouth")
