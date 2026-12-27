extends GutTest
## What a new player is shown on the join screen (owner, 2026-12-27): what each faction
## is, and no starts at the smaller Jovian stations, in a new world and a continued one.

const SCENARIOS: Array[StringName] = [&"b5:sandbox", &"b5:testbox", &"b5:pve", &"b5:pvp"]
const NO_STARTS: Array[String] = ["Europa Trade Station", "Ganymede Trade Station", "Callisto Trade Station"]


func after_each() -> void:
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _galaxy() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	return galaxy


func _assert_no_jovian_starts(galaxy: Galaxy) -> void:
	for title: String in ["Earth Alliance", "Jovian Colonies"]:
		var points := galaxy.spawns.spawn_points(galaxy.factions.find_by_name(title))
		var offered := []
		for zone: String in points:
			offered.append_array(points[zone])
		assert_has(offered, "Io Trade Station", title)
		for station in NO_STARTS:
			assert_does_not_have(offered, station, title)
			# What _request_spawn refuses a client's own pick by.
			assert_eq(SpawnService.resolve_spawn_point(points, "", station), [], "%s refused" % station)


func test_every_joinable_faction_says_what_a_player_does_there() -> void:
	for id in SCENARIOS:
		var scenario := load(Content.path_of(id)) as Scenario
		for f in ScenarioLoader.build_factions(scenario).all():
			if f.accept_players:
				assert_ne(f.description, "", "%s in %s" % [f.resource_name, id])


func test_descriptions_reach_clients() -> void:
	var registry := FactionRegistry.new()
	registry.create("Narn Regime", true).description = "Fight for Narn."
	var snapshot := WorldReplicator.snapshot_of(registry)
	assert_eq(FactionRegistry.from_data(snapshot.factions).find_by_name("Narn Regime").description, "Fight for Narn.")
	snapshot.factions.factions[0].erase("description")
	assert_eq(FactionRegistry.from_data(snapshot.factions).find_by_name("Narn Regime").description, "", "none is fine")


func test_the_join_screen_shows_the_picked_factions_description() -> void:
	var registry := FactionRegistry.new()
	registry.create("Narn Regime", true).description = "Fight for Narn."
	registry.create("Vree", true)
	var menu: Control = preload("res://ui/join_game/join_game.tscn").instantiate()
	add_child_autofree(menu)
	menu.build_faction_menu(registry)
	var label := menu.get_node("FactionDescription") as Label
	var first: TreeItem = menu.faction_tree.get_root().get_first_child()
	first.select(0)
	menu._on_faction_tree_item_selected()
	assert_eq(label.text, "Fight for Narn.")
	first.get_next().select(0)
	menu._on_faction_tree_item_selected()
	assert_eq(label.text, "", "one without shows nothing, not the last one's")
	first.select(0)
	menu.build_faction_menu(registry)
	assert_eq(label.text, "", "nothing picked yet")


func test_no_starts_at_the_smaller_jovian_stations_new_or_continued() -> void:
	var first := _galaxy()
	assert_true(first.start_new_world())
	_assert_no_jovian_starts(first)
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(first, store, 5000), OK)
	remove_child(first)
	first.free()
	var second := _galaxy()
	assert_true(second.continue_world(WorldSave.load_from(store)))
	store.close()
	_assert_no_jovian_starts(second)
	assert_ne(second.factions.find_by_name("Jovian Colonies").description, "",
			"descriptions come from the scenario, not the save")


func test_a_pilot_lost_near_europa_still_comes_back_there() -> void:
	var galaxy := _galaxy()
	assert_true(galaxy.start_new_world())
	var sol := galaxy.zones.get_system("Sol")
	var europa: Ship = sol.get_ships().filter(func(s: Ship) -> bool: return s.name == &"Europa Trade Station")[0]
	assert_false(europa.has_spawn_points)
	var colonies := galaxy.factions.find_by_name("Jovian Colonies")
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	sol.add_ship(fighter)
	fighter.faction_id = colonies.faction_id
	fighter.place(Transform3D(Basis(), europa.global_position + Vector3(3000, 0, 0)))
	var pilot := fighter.spawn_crew(Character.pilot_data("Ann", colonies.faction_id, 0, galaxy.ids.next_pilot()))
	assert_eq(sol.nearest_carrier_for(pilot, fighter), europa)
