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


## Every file in the save's folder with its content and time.
func _files() -> Dictionary:
	var out := {}
	for file in DirAccess.get_files_at(path.get_base_dir()):
		var at := path.get_base_dir().path_join(file)
		if not file.ends_with(SaveLock.SUFFIX):  # Never opened (SaveLock), and holds nothing.
			out[file] = [FileAccess.get_md5(at), FileAccess.get_modified_time(at)]
	return out


func test_one_from_before_names_and_ranks_is_refused_and_left_as_it_is() -> void:
	for format in [1, WorldSave.OLDEST_FORMAT - 1]:
		_save("b5:sandbox", format)
		var before := _files()
		var opened := OpenedWorld.open(path)
		assert_string_contains(opened.problem, "before names and ranks")
		assert_string_contains(opened.problem, "left as it is")
		assert_null(opened.store)
		assert_null(opened.saved)
		assert_eq(_files(), before, "no byte changed, no backup or log made")
		after_each()


func test_an_old_save_that_crashed_is_refused_too() -> void:
	# Its first save is still in the write-ahead log, so the file itself says no format.
	_save("b5:sandbox", WorldSave.OLDEST_FORMAT - 1)
	var live := SqliteSaveStore.new()
	assert_eq(live.open(path), OK)
	assert_eq(live.set_version(WorldSave.OLDEST_FORMAT - 2), OK)
	var crashed := path.get_base_dir().path_join("crashed.sqlite")
	for suffix in ["", "-wal"]:
		DirAccess.copy_absolute(path + suffix, crashed + suffix)
	live.close()
	assert_string_contains(OpenedWorld.open(crashed).problem, "before names and ranks")


func test_the_version_is_read_without_opening_the_database() -> void:
	_save("b5:sandbox")
	assert_eq(SqliteSaveStore.version_in_file(path), WorldSave.FORMAT_VERSION)
	assert_eq(SqliteSaveStore.version_in_file(path + ".none"), 0)
	var held := OpenedWorld.open(path)
	assert_eq(SqliteSaveStore.version_in_file(path), 0, "in use: not touched")
	held.close()


func test_a_missing_scenario_is_refused_not_overwritten() -> void:
	_save("narn:war")
	var opened := OpenedWorld.open(path)
	assert_string_contains(opened.problem, "narn:war")
	assert_null(opened.store)
