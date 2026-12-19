extends GutTest
## Saves slice 3 (#38): a server continues its world from its save. The
## world's records come back (factions, logins, game time, ID counters); its
## objects still come from its scenario until saves keep them (#39).

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)


func after_each() -> void:
	store.close()
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _galaxy() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	return galaxy


## A sandbox world played a while, saved at tick 5000; then taken down.
func _save_a_played_world() -> Dictionary:
	var first := _galaxy()
	assert_true(first.start_new_world())
	var ea := first.factions.find_by_name("Earth Alliance")
	ea.leader_id = 77
	ea.member_ids.append(999)  # A pilot of this run: gone after the restart.
	ea.accept_players = not ea.accept_players
	var raiders := first.factions.create("Raiders of Ran")
	first.state.players.log_in("Ivanova", "secret")
	for i in 50:
		first.ids.next_ship()
	first.state.objectives.post(Objective.Type.CUSTOM, 0, ea.faction_id, 1, {}, "Saved order")
	var before := {"ids": first.ids.to_data(), "factions": first.factions.size(), "raiders": raiders.faction_id,
			"accept_players": ea.accept_players}
	assert_eq(WorldSave.save(first, store, 5000), OK)
	remove_child(first)
	first.free()
	return before


func test_a_continued_world_keeps_its_factions_logins_and_counters() -> void:
	var before := _save_a_played_world()
	var galaxy := _galaxy()
	watch_signals(galaxy)
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	assert_signal_emitted(galaxy, "world_built")
	assert_eq(galaxy.factions.find_by_name("Earth Alliance").accept_players, before.accept_players,
			"faction changes kept")
	assert_eq(galaxy.factions.size(), before.factions, "a faction made in play kept")
	assert_eq(galaxy.factions.find_by_name("Raiders of Ran").faction_id, before.raiders)
	assert_eq(galaxy.state.players.log_in("Ivanova", "secret"), 1, "the login kept its player ID")
	assert_eq(galaxy.state.players.log_in("Ivanova", "guess"), PlayerRecords.REFUSED)
	assert_gt(galaxy.zones.systems().size(), 0, "its scenario's systems")
	var next_ship := galaxy.ids.next_ship()
	assert_true(next_ship >= int(before.ids.ship), "no ship ID handed out twice")


func test_a_continued_world_goes_on_from_its_game_time() -> void:
	_save_a_played_world()
	var galaxy := _galaxy()
	galaxy.continue_world(WorldSave.load_from(store))
	assert_eq(NetworkTime.tick, 5000, "the clock goes on from the save")


func test_a_continued_world_keeps_the_scenario_factions_doctrine() -> void:
	_save_a_played_world()
	var galaxy := _galaxy()
	galaxy.continue_world(WorldSave.load_from(store))
	var scenario := load(Content.path_of(Galaxy.DEFAULT_SCENARIO)) as Scenario
	for f in scenario.factions:
		if f.doctrine:
			assert_not_null(galaxy.factions.find_by_name(f.name).doctrine, "%s's doctrine (not saved)" % f.name)


func test_until_objects_are_saved_pilot_records_come_from_the_rebuilt_crews() -> void:
	# Members, leaders, objectives and air groups name pilots and ships by ID:
	# the scenario's rebuilt ones get IDs from 1 again (#39 saves objects).
	_save_a_played_world()
	var galaxy := _galaxy()
	galaxy.continue_world(WorldSave.load_from(store))
	var ea := galaxy.factions.find_by_name("Earth Alliance")
	assert_does_not_have(ea.member_ids, 999, "a pilot of the last run")
	assert_ne(ea.leader_id, 77)
	for o in galaxy.state.objectives.all():
		assert_ne(o.description, "Saved order")


func test_a_save_from_a_newer_game_is_not_loaded() -> void:
	_save_a_played_world()
	store.set_version(WorldSave.FORMAT_VERSION + 1)
	assert_false(WorldSave.readable(store), "never loaded, nor overwritten by a new world")
	store.set_version(WorldSave.FORMAT_VERSION)
	assert_true(WorldSave.readable(store))
