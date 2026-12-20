extends GutTest
## Saves slice 3 (#38): WorldSaver saves a running world every autosave
## interval (in the background) and once more when it shuts down.

var store: SaveStore
var galaxy: Galaxy


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.active_galaxy = true  # A world, as far as saving goes; nothing built.
	galaxy.game_name = "Autosaved"
	galaxy.saver.store = store
	galaxy.saver.interval_seconds = 600.0


func after_each() -> void:
	store.close()
	NetworkTime._tick = 0


func _saved() -> WorldSave.Saved:
	assert_eq(store.flush(), OK)
	return WorldSave.load_from(store)


func test_nothing_is_saved_before_the_interval() -> void:
	galaxy.saver.advance(599.0)
	assert_null(_saved())


func test_the_world_is_saved_once_the_interval_passes() -> void:
	NetworkTime._tick = 36000
	galaxy.saver.advance(300.0)
	galaxy.saver.advance(300.5)
	var saved := _saved()
	assert_not_null(saved)
	assert_eq(saved.game_name, "Autosaved")
	assert_eq(saved.tick, 36000, "at the game's tick")


func test_the_next_autosave_is_a_whole_interval_later() -> void:
	NetworkTime._tick = 100
	galaxy.saver.advance(601.0)
	NetworkTime._tick = 200
	galaxy.saver.advance(598.0)
	assert_eq(_saved().tick, 100, "not yet")
	galaxy.saver.advance(2.0)
	assert_eq(_saved().tick, 200)


func test_an_interval_of_zero_never_autosaves() -> void:
	galaxy.saver.interval_seconds = 0.0
	galaxy.saver.advance(100000.0)
	assert_null(_saved())


func test_no_world_nothing_to_save() -> void:
	galaxy.active_galaxy = false
	galaxy.saver.advance(601.0)
	assert_null(_saved())


func test_the_world_is_saved_when_it_shuts_down() -> void:
	NetworkTime._tick = 4242
	remove_child(galaxy)  # As when the game quits: Galaxy leaves the tree.
	var saved := WorldSave.load_from(store)
	assert_not_null(saved, "saved before returning, not queued")
	assert_eq(saved.tick, 4242)
	galaxy.free()


func test_pve_and_pvp_worlds_are_never_saved() -> void:
	# Owner, 2026-12-19: only persistent worlds (the Sandbox) use saves.
	for id in [&"b5:pve", &"b5:pvp"]:
		galaxy.scenario_id = id
		assert_false(galaxy.saves_world(), "%s is a match, not a world to keep" % id)
		galaxy.saver.advance(601.0)
		remove_child(galaxy)  # Its shutdown save too.
		add_child(galaxy)
	assert_null(_saved())
	galaxy.scenario_id = &"b5:sandbox"
	assert_true(galaxy.saves_world())
