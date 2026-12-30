extends GutTest
## A trade station has one bay, and docking arms beside it. Patrol fighters that turned
## for their first waypoint as they left it wedged against an arm for good, and one
## that drifted back into the bay stopped every launch after it, a player's too
## (owner's playtest at Proxima Station, 2026-12-25).

const Ticks := preload("res://tests/unit/ticks.gd")
## Ticks a fighter may take to be CLEAR metres from its station.
const PATIENCE := 1800
const CLEAR := 700.0


func after_each() -> void:
	NetworkTime._tick = 0


func test_patrol_fighters_get_clear_of_their_trade_stations() -> void:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	galaxy.scenario_id = &"b5:testbox"
	add_child_autofree(galaxy)
	assert_true(galaxy.start_new_world())
	for side in galaxy.factions.all():
		if side.doctrine and side.doctrine.station_patrols:  # Three from each, wherever it is.
			side.doctrine.station_patrols.own_system_by_gate = 3
			side.doctrine.station_patrols.own_system_remote = 3
	var since := {}  # Fighter -> [its station, the tick it was first seen, its name].
	var clear := {}
	for step in 110:
		await Ticks.run(30, step * 30, 3)
		for zone in galaxy.zones.systems():
			for station in zone.get_ships():
				if not station.is_station or station.name == &"Babylon 5":
					continue
				for ship in zone.get_ships():
					var off := ship.global_position.distance_to(station.global_position)
					if String(ship.name).begins_with("Auora_Starfury") and off < CLEAR and not since.has(ship):
						since[ship] = [station, step * 30, "%s of %s" % [ship.name, station.name]]
					elif since.has(ship) and since[ship][0] == station and off >= CLEAR and not clear.has(ship):
						clear[ship] = step * 30 - since[ship][1]
	assert_gte(since.size(), 10, "fighters launched")
	for ship: Variant in since:
		if clear.has(ship):
			assert_lte(clear[ship], PATIENCE, since[ship][2])
		else:
			assert_gt(since[ship][1] as int, 3300 - PATIENCE, "%s is still beside it" % since[ship][2])


func test_a_pilot_with_no_orders_stops_outside() -> void:
	# Its order called off as it launched: out of the way, but not adrift for good.
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var side := galaxy.factions.create("Earth Alliance")
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	var station := Content.instantiate(&"b5:ea_trade_station") as Ship
	station.ship_id = galaxy.ids.next_ship()
	system.add_station(station)
	station.faction_id = side.faction_id
	var fighter := Content.instantiate(&"b5:aurora_starfury") as Ship
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = side.faction_id
	var bay: Node3D = station.get_node("Spawner/Bay1")
	fighter.place(Transform3D(Basis(), bay.global_position))
	var pilot := fighter.spawn_crew(Character.pilot_data("Idle", side.faction_id, 0, galaxy.ids.next_pilot()))
	(fighter.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	await Ticks.run(1500, 1, 3)
	assert_gt(fighter.global_position.distance_to(bay.global_position), CargoRun.LEFT_BAY)
	assert_lt(fighter.linear_velocity.length(), 5.0, "at rest")


func test_the_ready_room_has_no_other_camera_to_change_to() -> void:
	var room := preload("res://ship_systems/workstations/ready_room.tscn").instantiate() as Console
	add_child_autofree(room)
	room.change_camera()  # GUT fails this test on any error.
	assert_false(room.has_node("Camera3DPilot"))
