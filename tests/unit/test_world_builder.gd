extends GutTest
## WorldBuilder: the one path a world starts by (a scenario today, a save
## later): check it, create its factions, load its scenes, add its systems,
## place its ships and crews. Only the machine that runs the world builds one;
## offline counts as that. With no loading screen connected (tests), the
## scenes load at once.

var galaxy: Galaxy


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func test_a_new_world_is_built_from_its_scenario() -> void:
	watch_signals(galaxy)
	assert_true(galaxy.start_new_world())
	assert_signal_emitted(galaxy, "world_built")
	assert_gt(galaxy.zones.systems().size(), 0, "the scenario's systems")
	var ships := 0
	for system in galaxy.zones.systems():
		ships += system.get_ships().size()
	assert_gt(ships, 0, "and its ships")
	assert_not_null(galaxy.factions.find_by_name("Earth Alliance"), "its factions")
	assert_true(galaxy.active_galaxy)


func test_a_world_is_built_once() -> void:
	galaxy.start_new_world()
	var systems: int = galaxy.zones.systems().size()
	assert_false(galaxy.start_new_world())
	assert_eq(galaxy.zones.systems().size(), systems)


func test_a_host_may_spawn_once_its_world_is_built() -> void:
	var systems_then := []
	galaxy.ready_to_spawn.connect(func() -> void: systems_then.append(galaxy.zones.systems().size()))
	galaxy.start_new_world(true)
	assert_eq(systems_then.size(), 1)
	assert_gt(systems_then[0], 0, "spawn points exist by then")


func test_a_dedicated_server_does_not_spawn_itself() -> void:
	watch_signals(galaxy)
	galaxy.start_new_world(false)
	assert_signal_not_emitted(galaxy, "ready_to_spawn")


func test_a_world_still_builds_when_its_scenes_arrive_later() -> void:
	# The loading screen calls back frames later. Nothing but the Galaxy held
	# the builder then, so it was freed and the callback hit a null instance.
	var later := []
	galaxy.scene_loader = func(paths: PackedStringArray, done: Callable) -> void:
		later.append(func() -> void: WorldBuilder.load_now(paths, done))
	watch_signals(galaxy)
	assert_true(galaxy.start_new_world())
	assert_signal_not_emitted(galaxy, "world_built", "still loading")
	await wait_process_frames(2)
	later[0].call()
	assert_signal_emitted(galaxy, "world_built")


func test_the_scenario_sets_the_respawn_rules() -> void:
	var scenario := load(Content.path_of(Galaxy.DEFAULT_SCENARIO)).duplicate() as Scenario
	scenario.respawn = RespawnRules.new()
	scenario.respawn.mode = RespawnRules.Mode.NONE
	galaxy.spawns.rules.mode = RespawnRules.Mode.NEAREST_CARRIER
	var builder := WorldBuilder.new(galaxy)
	assert_true(builder.start_scenario(scenario, WorldBuilder.load_now))
	assert_eq(galaxy.spawns.rules.mode, RespawnRules.Mode.NONE)
	assert_ne(galaxy.spawns.rules, scenario.respawn, "a copy: play never changes the scenario")


func test_without_respawn_rules_a_scenario_gets_the_default() -> void:
	var scenario := load(Content.path_of(Galaxy.DEFAULT_SCENARIO)).duplicate() as Scenario
	scenario.respawn = null
	galaxy.spawns.rules.mode = RespawnRules.Mode.NONE  # Left by an earlier world.
	assert_true(WorldBuilder.new(galaxy).start_scenario(scenario, WorldBuilder.load_now))
	assert_eq(galaxy.spawns.rules.mode, RespawnRules.Mode.NEAREST_CARRIER)


func test_the_sandbox_is_in_ran_and_not_an_arena() -> void:
	# Owner, 2026-12-07: the Sandbox is no arena (PvP is).
	galaxy.start_new_world()
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	assert_not_null(ran)
	if ran == null:
		return
	assert_false(ran.arena)
	assert_true(ran.players_use_any_console)


func test_the_sandbox_systems_have_places_and_beacons_in_hyperspace() -> void:
	# Owner, 2026-12-14: Sandbox gets its routes from the star catalogue like
	# every scenario; this keeps a later change from cutting them.
	galaxy.start_new_world()
	var hyperspace := galaxy.zones.hyperspace()
	assert_not_null(hyperspace)
	if hyperspace == null:
		return
	var beacons := {}
	for o in hyperspace.get_objects():
		if o.tachyon_halo_m > 0.0:
			beacons[String(o.name)] = o.global_position
	for id in [&"b5:ran", &"b5:sol_system"]:
		var system := galaxy.zones.system_for_content(id)
		assert_true(system.has_hyperspace_point(), "%s has a place in hyperspace" % id)
		var beacon := "%s Beacon" % system.title()
		assert_has(beacons, beacon)
		if beacons.has(beacon):
			assert_almost_eq(beacons[beacon], system.hyperspace_point, Vector3.ONE * 1e-3)


func test_a_scenarios_rules_come_from_it_not_from_the_system() -> void:
	# Owner, 2026-12-06: arena and any-console are the scenario's, so Ran
	# itself stays plain in other scenarios.
	var scenario := load(Content.path_of(Galaxy.DEFAULT_SCENARIO)).duplicate() as Scenario
	scenario.arena_systems.assign([&"b5:ran"])
	assert_true(WorldBuilder.new(galaxy).start_scenario(scenario, WorldBuilder.load_now))
	assert_true(galaxy.zones.system_for_content(&"b5:ran").arena, "its wings fight each other")
	var plain: System = (Content.instantiate(&"b5:ran") as System)
	assert_false(plain.arena, "Ran itself stays plain")
	assert_false(plain.players_use_any_console)
	plain.free()


func test_free_ships_start_beside_their_body_moving_with_it() -> void:
	# The Hyperion waits by Io Station (owner, 2026-12-22; it was beside B5).
	galaxy.start_new_world()
	var sol := galaxy.zones.system_for_content(&"b5:sol_system")
	var found := sol.get_ships().filter(func(s: Ship) -> bool: return s.name == "EASS Hyperion")
	assert_eq(found.size(), 1, "the Hyperion is in Sol")
	if found.is_empty():
		return
	var hyperion: Ship = found[0]
	var t := System.seconds_at(NetworkTime.tick)
	var io := sol.ephemeris.position_of(&"io_station", t)
	assert_almost_eq(hyperion.position - io, Vector3(5000, 0, 0), Vector3.ONE * 1e-3, "5 km off Io Station")
	assert_almost_eq(hyperion.linear_velocity, sol.ephemeris.velocity_of(&"io_station", t), Vector3.ONE * 1e-6)
