extends GutTest
## Testbox (`b5:testbox`, owner 2026-12-06): the scenario used most for testing,
## players may pick it too. Three zones, Ran, hyperspace and Sol (the Sun,
## Jupiter and Io; Sol's gate orbits Io), and a ship can jump Ran -> hyperspace
## -> Sol and back: each gate has a point in hyperspace, 50 km apart (owner,
## 2026-12-12: placeholder routes, test_hyperspace_routes.gd).

const ZONES: Array[StringName] = [&"b5:ran", &"b5:hyperspace", &"b5:sol_system"]

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func _scenario() -> Scenario:
	return load(Content.path_of(&"b5:testbox")) as Scenario


func _build() -> void:
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())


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


func test_it_builds_ran_hyperspace_and_sol() -> void:
	_build()
	for id in ZONES:
		assert_not_null(galaxy.zones.system_for_content(id), id)
	assert_eq(galaxy.zones.systems().size(), 3)


func test_each_system_has_a_gate() -> void:
	_build()
	for id in [&"b5:ran", &"b5:sol_system"]:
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


func test_ran_and_sol_are_50_km_apart_in_hyperspace() -> void:
	_build()
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var sol := galaxy.zones.system_for_content(&"b5:sol_system")
	assert_true(ran.has_hyperspace_point())
	assert_true(sol.has_hyperspace_point())
	assert_almost_eq(ran.hyperspace_point.distance_to(sol.hyperspace_point), 50000.0, 1.0)
	assert_false(galaxy.zones.hyperspace().has_hyperspace_point(), "hyperspace itself has none")


func test_the_wings_are_allies_and_take_players() -> void:
	var factions := ScenarioLoader.build_factions(_scenario())
	for wing in ["Alpha Wing", "Beta Wing", "Delta Wing", "Zeta Wing"]:
		var f := factions.find_by_name(wing)
		assert_not_null(f, wing)
		if f:
			assert_true(f.accept_players, wing)
	assert_false(Hostility.hostile(factions.find_by_name("Alpha Wing"), factions.find_by_name("Zeta Wing"),
			false))
	assert_true(_scenario().arena_systems.is_empty(), "no arena")


func test_babylon_5_has_launch_bays_crewed_for_players_to_launch() -> void:
	_build()
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var b5: SpaceObject = null
	for o in ran.get_objects():
		if o.name == "Babylon 5":
			b5 = o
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
	# Hyperspace has no markers yet: from Ran, fly on the way you came out.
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
