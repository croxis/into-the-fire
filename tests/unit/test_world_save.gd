extends GutTest
## Saves slice 3 (#38): a world's own records (not its objects, #39) saved to
## one SQLite database and loaded into a fresh Galaxy. In-memory databases only.

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)


func after_each() -> void:
	store.close()


func _galaxy() -> Galaxy:
	return autofree(preload("res://Galaxy.tscn").instantiate())


## A world with something in every record a save keeps.
func _played_world() -> Galaxy:
	var galaxy := _galaxy()
	galaxy.game_name = "Babylon 4"
	galaxy.scenario_id = &"b5:testbox"
	galaxy.state.world_seed = 123456789
	var ea := galaxy.factions.create("Earth Alliance")
	ea.ranks = PackedStringArray(["Ensign", "Lieutenant", "Commander"])
	ea.rank_titles = PackedStringArray(["Ens", "Lt", "Cmdr"])
	ea.leader_id = 4
	ea.leader_player_id = 2
	ea.accept_players = true
	var b5 := galaxy.factions.create("Babylon 5")
	b5.parent_faction = ea
	b5.member_ids.assign([4, 9])
	var raiders := galaxy.factions.create("Raiders")
	raiders.active = false
	galaxy.factions.set_score(b5, raiders, -37)
	galaxy.factions.set_score(ea, raiders, 4)
	for i in 3:
		galaxy.ids.next_ship()
	for i in 12:
		galaxy.ids.next_pilot()
	galaxy.state.players.log_in("Ivanova", "secret")
	galaxy.state.players.log_in("Garibaldi", "jack")
	var board := galaxy.state.objectives
	var patrol := board.post(Objective.Type.PATROL, 4, b5.faction_id, 2, {
			"anchor_ship_id": 1, "system": "b5", "radius": 2500.125,
			"route": [Vector3(1.5, -2.25, 1e9), Vector3(0.1, 0.2, 0.3)], "console": ^"Consoles/Helm",
			"open": true, "kind": &"patrol"}, "Patrol around Babylon 5")
	board.claim(patrol.id, 9, b5, galaxy.factions)
	board.assign(Objective.Type.INTERCEPT, 0, 9, b5.faction_id,
			{"position": Vector3(-1234.5678, 0.0, 98765.4321)}, "Intercept")
	board.assign(Objective.Type.TRAVEL, 0, 4, b5.faction_id, {}, "Travel").expires_tick = 9000
	galaxy.state.air_groups.add(1, "Alpha", 4)
	galaxy.state.air_groups.add(1, "Alpha", 9)
	galaxy.state.air_groups.add_wing(1, "Zeta")
	return galaxy


func test_a_saved_world_loads_into_a_fresh_galaxy_with_the_same_records() -> void:
	var before := _played_world()
	assert_eq(WorldSave.save(before, store, 54321), OK)

	var saved := WorldSave.load_from(store)
	assert_not_null(saved, "a save was found")
	var after := _galaxy()
	saved.restore(after)

	assert_eq(saved.tick, 54321, "game time")
	assert_eq(after.game_name, "Babylon 4")
	assert_eq(after.scenario_id, &"b5:testbox")
	assert_eq(after.state.world_seed, 123456789)
	assert_eq(after.factions.to_data(), before.factions.to_data(), "factions")
	assert_eq(after.state.players.to_data(), before.state.players.to_data(), "logins")
	assert_eq(after.state.players.log_in("Ivanova", "secret"), 1, "a login still works")
	assert_eq(after.ids.to_data(), before.ids.to_data(), "ID counters")
	assert_eq(_objectives(after), _objectives(before), "objectives")
	assert_eq(after.state.air_groups.to_data(), before.state.air_groups.to_data(), "air groups")


func test_a_part_filled_contract_comes_back_with_its_escrow() -> void:
	var before := _played_world()
	var ledger := before.state.economy.ledger
	var fund := ledger.account(Account.Owner.STATION, 5, Account.FUND_OPERATING)
	var seller := ledger.account(Account.Owner.PLAYER, 1)
	ledger.mint(fund, 1000, "test")
	var b5 := before.factions.find_by_name("Babylon 5")
	var contract := before.state.objectives.post_delivery(0, b5.faction_id, 5, &"b5:water", 50, 4, fund,
			"Deliver water", 9000)
	before.state.objectives.deliver(5, &"b5:water", 20, b5, before.factions, seller)
	assert_eq(WorldSave.save(before, store, 1), OK)
	var after := _galaxy()
	WorldSave.load_from(store).restore(after)
	assert_eq(_objectives(after), _objectives(before))
	after.state.objectives.cancel(contract.id)
	assert_eq(after.state.economy.ledger.get_account(fund.id).balance, 920, "what is left goes back to who posted it")
	assert_eq(after.state.economy.ledger.get_account(seller.id).balance, 80)


func test_the_mods_it_was_saved_with_are_kept() -> void:
	WorldSave.save(_played_world(), store, 1)
	assert_eq(WorldSave.load_from(store).mods, Content.registry.signature())


func test_an_empty_database_holds_no_save() -> void:
	assert_null(WorldSave.load_from(store))


func test_saving_again_replaces_the_last_save() -> void:
	var galaxy := _played_world()
	WorldSave.save(galaxy, store, 100)
	galaxy.state.players.log_in("Sheridan", "starkiller")
	galaxy.factions.create("Minbari")
	assert_eq(WorldSave.save(galaxy, store, 200), OK)
	var saved := WorldSave.load_from(store)
	var after := _galaxy()
	saved.restore(after)
	assert_eq(saved.tick, 200)
	assert_eq(after.state.players.size(), 3)
	assert_eq(after.factions.to_data(), galaxy.factions.to_data())


func test_an_autosave_is_queued_and_written_in_the_background() -> void:
	var galaxy := _played_world()
	WorldSave.queue_save(galaxy, store, 300)
	galaxy.state.players.log_in("Sheridan", "starkiller")  # After the copy: not in this save.
	assert_eq(store.flush(), OK)
	var after := _galaxy()
	var saved := WorldSave.load_from(store)
	saved.restore(after)
	assert_eq(saved.tick, 300)
	assert_eq(after.state.players.size(), 2, "the records were copied when it was queued")


func test_a_save_has_the_format_version() -> void:
	WorldSave.save(_played_world(), store, 1)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)


func _objectives(galaxy: Galaxy) -> Array:
	return galaxy.state.objectives.all().map(func(o: Objective) -> Dictionary: return o.to_data())


func test_a_format_19_save_has_no_player_leaders() -> void:
	assert_eq(WorldSave.save(_played_world(), store, 1), OK)
	assert_eq(store.transaction([["ALTER TABLE factions DROP COLUMN leader_player_id"],
			store.version_statement(19)]), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)
	var after := _galaxy()
	WorldSave.load_from(store).restore(after)
	var ea := after.factions.find_by_name("Earth Alliance")
	assert_eq([ea.leader_id, ea.leader_player_id], [4, 0])


func test_a_format_11_save_keeps_its_objectives_without_rewards() -> void:
	var before := _played_world()
	assert_eq(WorldSave.save(before, store, 1), OK)
	assert_eq(store.transaction([["DROP TABLE objective_rewards"], store.version_statement(11)]), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_true(store.has_table("objective_rewards"))
	var after := _galaxy()
	WorldSave.load_from(store).restore(after)
	assert_eq(_objectives(after), _objectives(before))
