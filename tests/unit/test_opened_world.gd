extends GutTest
## Saves slice 8 (#43): opening a world's save to host it (OpenedWorld): a new
## one, one to continue, or why it can't be. What the server and the menu share.

var path: String


func before_each() -> void:
	path = "user://test_opened_%d/w.sqlite" % Time.get_ticks_usec()


func after_each() -> void:
	var dir := path.get_base_dir()
	if DirAccess.dir_exists_absolute(dir):
		for file in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir)


func _save(scenario: String, format := WorldSave.FORMAT_VERSION) -> void:
	var opened := OpenedWorld.open(path)
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = StringName(scenario)
	galaxy.game_name = "Kept"
	assert_eq(WorldSave.save(galaxy, opened.store, 100), OK)
	assert_eq(opened.store.set_version(format), OK)
	opened.close()


func test_a_new_name_is_a_new_world() -> void:
	var opened := OpenedWorld.open(path)
	assert_eq(opened.problem, "")
	assert_not_null(opened.store)
	assert_null(opened.saved)
	opened.close()


func test_a_saved_world_comes_back() -> void:
	_save("b5:sandbox")
	var opened := OpenedWorld.open(path)
	assert_eq(opened.problem, "")
	assert_eq(opened.saved.game_name, "Kept")
	opened.close()


func test_one_that_cannot_load_says_why_and_is_closed() -> void:
	_save("b5:sandbox", WorldSave.FORMAT_VERSION + 1)
	var opened := OpenedWorld.open(path)
	assert_string_contains(opened.problem, "newer")
	assert_null(opened.store, "closed: nothing can write to it")
	assert_null(opened.saved)


func test_a_missing_scenario_is_refused_not_overwritten() -> void:
	_save("narn:war")
	var opened := OpenedWorld.open(path)
	assert_string_contains(opened.problem, "narn:war")
	assert_null(opened.store)
