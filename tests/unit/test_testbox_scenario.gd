extends GutTest
## Testbox (`b5:testbox`, owner 2026-12-06): the scenario used most for testing,
## players may pick it too. Three zones, Ran, hyperspace and Sol (the Sun,
## Jupiter and Io; Sol's gate orbits Io), and a ship can jump Ran -> hyperspace
## -> Sol and back: each is at its star's place in hyperspace, 105 km apart
## (test_star_distances.gd, test_hyperspace_routes.gd).

const ZONES: Array[StringName] = [&"b5:ran", &"b5:hyperspace", &"b5:sol_system", &"b5:proxima"]
const WINGS: Array[String] = ["Alpha Wing", "Beta Wing", "Delta Wing", "Zeta Wing"]

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func _scenario() -> Scenario:
	return load(Content.path_of(&"b5:testbox")) as Scenario


func _build() -> void:
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())


func _named(system: System, object_name: String) -> SpaceObject:
	for o in system.get_objects() if system else []:
		if o.name == object_name:
			return o
	return null


func _gate_in(system: System) -> SpaceObject:
	for o in system.get_objects() if system else []:
		if o.get_component(JumpGateControl):
			return o
	return null


func test_testbox_scenario_is_valid() -> void:
	var registry := ContentRegistry.new()
	registry.load_manifest("res://content/babylon5.cfg")
	var testbox := load(registry.path_of(&"b5:testbox")) as Scenario
	assert_not_null(testbox)
	if testbox == null:
		return
	assert_eq(ScenarioLoader.validate(testbox, registry), PackedStringArray())
	assert_eq(testbox.title, "Testbox")
	assert_has(ScenarioLoader.choices(registry), [&"b5:testbox", "Testbox"], "a game type")


func test_it_builds_ran_hyperspace_sol_and_proxima() -> void:
	_build()
	for id in ZONES:
		assert_not_null(galaxy.zones.system_for_content(id), id)
	assert_eq(galaxy.zones.systems().size(), 4)


func test_each_system_has_a_gate() -> void:
	_build()
	for id in [&"b5:ran", &"b5:sol_system", &"b5:proxima"]:
		assert_not_null(_gate_in(galaxy.zones.system_for_content(id)), id)


func test_the_sol_gate_orbits_io() -> void:
	_build()
	var sol := galaxy.zones.system_for_content(&"b5:sol_system")
	var gate := _gate_in(sol)
	assert_not_null(gate)
	if gate == null:
		return
	var rails := gate.get_component(OrbitRails) as OrbitRails
	assert_true(rails.is_active(), "on rails")
	assert_eq(rails.body_id, &"jump_gate")
	var io := sol.ephemeris.position_of(&"io", 0.0)
	assert_almost_eq(sol.ephemeris.position_of(&"jump_gate", 0.0).distance_to(io), 4500.0e3, 1.0)
	var bodies := load(Content.path_of(sol.celestial_system_id)) as CelestialSystem
	assert_eq(bodies.find(&"jump_gate").parent_id, &"io")


func test_ran_and_sol_have_places_in_hyperspace() -> void:
	_build()
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var sol := galaxy.zones.system_for_content(&"b5:sol_system")
	assert_true(ran.has_hyperspace_point())
	assert_true(sol.has_hyperspace_point())
	assert_almost_eq(ran.hyperspace_point.distance_to(sol.hyperspace_point), 105000.0, 200.0)
	assert_false(galaxy.zones.hyperspace().has_hyperspace_point(), "hyperspace itself has none")


func test_players_join_babylon_5_and_it_has_no_wing_factions() -> void:
	# Carrier air groups slice 3 (owner, 2026-12-16): wings are Babylon 5's air
	# group, not factions.
	var factions := ScenarioLoader.build_factions(_scenario())
	var b5 := factions.find_by_name("Babylon 5")
	assert_not_null(b5)
	if b5:
		assert_true(b5.accept_players, "players join Babylon 5, then pick a wing of its air group")
	for f: Faction in factions.all():
		assert_false(f.resource_name.ends_with(" Wing"), f.resource_name + ": wings are air groups now, not factions")
	assert_true(_scenario().arena_systems.is_empty(), "no arena")


func test_io_station_is_part_of_the_jovian_colonies_which_players_may_join() -> void:
	# Owner, 2026-12-22: Io's station merged into the Jovian Colonies (no faction
	# of its own), which take players and patrol by Io's old doctrine.
	var factions := ScenarioLoader.build_factions(_scenario())
	assert_null(factions.find_by_name("Io Station"), "no Io Station faction")
	var colonies := factions.find_by_name("Jovian Colonies")
	assert_not_null(colonies)
	if colonies == null:
		return
	assert_true(colonies.accept_players, "players may join the Jovian Colonies")
	assert_not_null(colonies.doctrine, "the Colonies' stations patrol")
	if colonies.doctrine:
		assert_eq(colonies.doctrine.station_patrols.own_system_by_gate, 1)  # Owner, 2026-12-30.
	var earthforce := factions.find_by_name("Earthforce")
	assert_not_null(earthforce, "Earthforce, for the moon stations' pilots")
	if earthforce:
		assert_eq(earthforce.parent_faction, factions.find_by_name("Earth Alliance"))
		# Without one its pilots, on patrol or escorting, fight nobody and never retreat.
		assert_not_null(earthforce.get_doctrine(), "its pilots fight")


func test_a_jovian_colonies_player_may_start_at_io_but_no_moon_station() -> void:
	# Owner, 2026-12-27: too little happens at the moons for a new player.
	_build()
	var colonies := galaxy.factions.find_by_name("Jovian Colonies")
	var points: Dictionary = galaxy.spawns.spawn_points(colonies)
	var names: Array = []
	for system_name: String in points:
		names.append_array(points[system_name])
	assert_has(names, "Io Trade Station")
	for station in ["Europa Trade Station", "Ganymede Trade Station", "Callisto Trade Station"]:
		assert_does_not_have(names, station)


func test_babylon_5s_air_group_is_four_empty_wings_players_pick_from() -> void:
	# Owner, 2026-12-16: no NPC pilots (the wings are for players, as before),
	# and players pick their wing at join, as in PvE.
	assert_true(_scenario().players_pick_wing)
	_build()
	assert_true(galaxy.spawns.players_pick_wing, "the server's join rules")
	var b5 := _named(galaxy.zones.system_for_content(&"b5:ran"), "Babylon 5")
	assert_not_null(b5)
	if b5 == null:
		return
	assert_eq(galaxy.state.air_groups.wings(b5.ship_id), PackedStringArray(WINGS + ["B5 Cargo Flight", "B5 Reserve"]),
			"and its NPCs: shuttle pilots (#63), and fighter pilots a wing leader can summon (#113)")
	for wing in WINGS:
		assert_eq(galaxy.state.air_groups.pilots(b5.ship_id, wing), [] as Array[int], wing)


func test_a_player_spawns_aboard_babylon_5_in_the_wing_they_picked() -> void:
	_build()
	var players: Players = galaxy.get_node("Players")
	players.check_player("Ivanova", "pw", multiplayer.get_unique_id())
	galaxy.spawns._request_spawn(galaxy.factions.find_by_name("Babylon 5").faction_id, "", "", "Zeta Wing")
	var player := galaxy.zones.player_character(players.get_node("Ivanova").player_id)
	assert_not_null(player, "spawned")
	if player:
		assert_eq(galaxy.state.air_groups.wing_of(player.pilot_id), "Zeta Wing")


func test_babylon_5_has_launch_bays_crewed_for_players_to_launch() -> void:
	_build()
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var b5 := _named(ran, "Babylon 5")
	assert_not_null(b5)
	if b5 == null:
		return
	var deck := b5.get_node_or_null("Consoles/DeckControl") as Console
	assert_not_null(deck)
	if deck:
		assert_not_null(deck.occupant, "deck control is crewed: fighters get clearance")


func test_a_scenario_point_for_a_system_it_does_not_load_is_a_problem() -> void:
	var bad := _scenario().duplicate()
	bad.hyperspace_points = {&"b5:nowhere": Vector3.ZERO} as Dictionary[StringName, Vector3]
	var problems := ScenarioLoader.validate(bad, Content.registry)
	assert_eq(problems.size(), 1)


func test_out_of_rans_gate_sol_is_straight_ahead() -> void:
	# The exit faces the nearest beacon: fly on the way you came out.
	_build()
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var sol := galaxy.zones.system_for_content(&"b5:sol_system")
	var drive := _gate_in(ran).get_component(JumpDrive) as JumpDrive
	drive.open(0)
	drive.server_tick(drive.vortex_tick())
	var exit := drive.exit_point()
	assert_not_null(exit)
	if exit == null:
		return
	var ahead := exit.global_basis.z  # Rides out of the mouth along +Z.
	var to_sol := sol.hyperspace_point - exit.global_position
	assert_lt(rad_to_deg(ahead.angle_to(to_sol)), 2.0)
	assert_gt(to_sol.length(), 15000.0 + 20000.0, "a real trip before Sol's gate opens")
