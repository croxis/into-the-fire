extends GutTest
## Saves slice 8 (#43): the host of a continued world goes back into their own
## character, as a player who logs in does; asked to pick a spawn they would be
## refused ("already in the world").

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)


func after_each() -> void:
	store.close()
	NetworkTime._tick = 0
	LocalGameManager.player_id = -1


func _galaxy() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	return galaxy


func _saved_with_host_aboard() -> WorldSave.Saved:
	var world := _galaxy()
	assert_true(world.start_new_world())
	world.state.players.log_in("Someone", "")
	var player_id := world.state.players.log_in("Ivanova", "secret")
	var hyperion: Ship
	for system in world.zones.systems():
		for ship in system.get_ships():
			if Content.registry.id_of(ship.scene_file_path) == &"b5:hyperion":
				hyperion = ship
	world.spawns.enter_world(hyperion, "Ivanova", world.factions.get_by_id(hyperion.faction_id), 1, player_id)
	assert_eq(WorldSave.save(world, store, 1000), OK)
	remove_child(world)
	world.free()
	return WorldSave.load_from(store)


func test_the_host_resumes_their_character() -> void:
	var saved := _saved_with_host_aboard()
	var galaxy := _galaxy()
	var flow := JoinFlow.new(galaxy)
	add_child_autofree(flow)
	galaxy.state.players = saved.players  # As entry does: the host logs in to the saved world.
	galaxy.get_node("Players").register_player("Ivanova", "secret", 1)
	assert_true(galaxy.continue_world(saved, true))
	var host := galaxy.zones.player_character(2)
	assert_not_null(host)
	assert_true(host.player_connected, "back at the controls")
	assert_eq(host.multiplayer_id, 1)
	assert_eq(LocalGameManager.player_id, 2, "their ID in the save, not a new one")
	assert_false(flow.menu.visible, "no spawn to pick")


func test_a_host_new_to_the_world_picks_a_spawn() -> void:
	var saved := _saved_with_host_aboard()
	var galaxy := _galaxy()
	var flow := JoinFlow.new(galaxy)
	add_child_autofree(flow)
	galaxy.state.players = saved.players
	galaxy.get_node("Players").register_player("Marcus", "", 1)
	assert_true(galaxy.continue_world(saved, true))
	assert_true(flow.menu.visible)
	assert_false(galaxy.zones.player_character(2).player_connected, "Ivanova waits for her player")
