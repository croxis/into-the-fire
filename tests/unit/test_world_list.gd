extends GutTest
## Saves slice 8 (#43): the worlds in a save folder, for the main menu. Listing
## reads copies, so it never changes, migrates or makes a file; a world that
## can't be loaded says why; names become safe file names, and a taken one is
## refused; deleting moves a world's files to the trash.

var dir: String


func before_each() -> void:
	dir = "user://test_worlds_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)


func after_each() -> void:
	for folder in [dir + "/trash", dir]:
		if DirAccess.dir_exists_absolute(folder):
			for file in DirAccess.get_files_at(folder):
				DirAccess.remove_absolute(folder.path_join(file))
			DirAccess.remove_absolute(folder)


## A save of [param scenario] at format [param format]; left open when [param keep_open].
func _save(world: String, game_name := "My game", scenario := "b5:sandbox", saved_unix := 1000,
		format := WorldSave.FORMAT_VERSION) -> SqliteSaveStore:
	var store := SqliteSaveStore.new()
	assert_eq(store.open(dir.path_join(world + ".sqlite")), OK)
	assert_eq(store.transaction([[WorldSave.SCHEMA[0]],
			["INSERT INTO meta (singleton, game_name, scenario_id, world_seed, tick, tickrate, saved_unix)"
			+ " VALUES (1, ?, ?, 5, 5000, 60, ?)", [game_name, scenario, saved_unix]],
			store.version_statement(format)]), OK)
	return store


func _write(file: String, text: String) -> void:
	var f := FileAccess.open(dir.path_join(file), FileAccess.WRITE)
	f.store_string(text)
	f.close()


## Every file in the folder with its content and time.
func _fingerprint() -> Dictionary:
	var out := {}
	for file in DirAccess.get_files_at(dir):
		var path := dir.path_join(file)
		out[file] = [FileAccess.get_md5(path), FileAccess.get_modified_time(path)]
	return out


func test_worlds_are_listed_newest_first_with_their_game_type() -> void:
	_save("old", "Old one", "b5:sandbox", 1000).close()
	_save("new", "New one", "b5:testbox", 2000).close()
	var worlds := WorldList.in_dir(dir)
	assert_eq(worlds.map(func(w: WorldList.Entry) -> String: return w.world), ["new", "old"])
	assert_eq(worlds[0].game_name, "New one")
	assert_eq(worlds[0].game_type, "Testbox", "the scenario's title")
	assert_eq(worlds[0].last_played, 2000)
	assert_eq(worlds[0].problem, "")


func test_no_folder_is_no_worlds_and_makes_none() -> void:
	assert_eq(WorldList.in_dir(dir + "/nowhere").size(), 0)
	assert_false(DirAccess.dir_exists_absolute(dir + "/nowhere"))


func test_listing_changes_no_file() -> void:
	_save("done").close()
	_save("older", "Older", "b5:sandbox", 1, 1).close()
	_write("junk.sqlite", "not a database")
	# As a crash leaves one: the world still in the write-ahead log.
	var open := _save("live", "Live")
	for suffix in ["", "-wal"]:
		DirAccess.copy_absolute(dir.path_join("live.sqlite" + suffix), dir.path_join("crashed.sqlite" + suffix))
	open.close()
	var before := _fingerprint()
	var worlds := WorldList.in_dir(dir)
	assert_eq(_fingerprint(), before, "no file changed, made or removed")
	var crashed: WorldList.Entry = worlds.filter(func(w: WorldList.Entry) -> bool: return w.world == "crashed")[0]
	assert_eq(crashed.game_name, "Live", "read from the log")
	assert_true(crashed.unclean, "in use, or not closed properly")
	var older: WorldList.Entry = worlds.filter(func(w: WorldList.Entry) -> bool: return w.world == "older")[0]
	assert_string_contains(older.problem, "before names and ranks")
	assert_eq(older.game_name, "Older", "still listed by its name")


func test_a_world_that_cannot_load_says_why() -> void:
	_save("newer", "N", "b5:sandbox", 1, WorldSave.FORMAT_VERSION + 1).close()
	_save("modded", "M", "narn:war", 1).close()
	_save("match", "P", "b5:pvp", 1).close()
	_write("junk.sqlite", "not a database, only some text")
	_write("empty.sqlite", "")
	_write("bad name.sqlite", "")
	var problems := {}
	for w in WorldList.in_dir(dir):
		problems[w.world] = w.problem
	assert_string_contains(problems["newer"], "newer version")
	assert_string_contains(problems["modded"], "narn")
	assert_string_contains(problems["match"], "PvP")
	assert_string_contains(problems["junk"], "amaged")
	assert_string_contains(problems["empty"], "Empty")
	assert_string_contains(problems["bad name"], "Rename")


func test_only_plain_names_are_world_names() -> void:
	for good in ["default", "My_World-2"]:
		assert_true(WorldList.valid_name(good), good)
	for bad in ["", "../x", "a/b", "a b", "a.b", "x\n", "é"]:
		assert_false(WorldList.valid_name(bad), bad)


func test_a_game_name_becomes_a_plain_file_name() -> void:
	assert_eq(WorldList.name_for("default"), "default")
	assert_eq(WorldList.name_for("  My World! "), "My_World")
	assert_eq(WorldList.name_for("../../etc/passwd"), "etc_passwd")
	assert_eq(WorldList.name_for("Вавилон"), "", "nothing left: refused")
	assert_true(WorldList.name_for("a".repeat(500)).length() <= 64)


func test_a_taken_name_is_refused_and_a_free_one_suggested() -> void:
	assert_eq(WorldList.new_name_problem(dir, "My World"), "")
	_write("My_World.sqlite", "")
	assert_string_contains(WorldList.new_name_problem(dir, "My World"), "already")
	assert_string_contains(WorldList.new_name_problem(dir, "my world"), "already", "Windows ignores case")
	assert_string_contains(WorldList.new_name_problem(dir, "!!!"), "letter")
	assert_eq(WorldList.free_name(dir, "My World"), "My World 2")
	assert_eq(WorldList.free_name(dir, "Other"), "Other")
	_write("My_World_2.sqlite", "")
	assert_eq(WorldList.free_name(dir, "My World"), "My World 3")


func test_a_leftover_log_keeps_its_name_taken() -> void:
	# SQLite would replay it into a new database of that name.
	_write("gone.sqlite-wal", "x")
	assert_string_contains(WorldList.new_name_problem(dir, "gone"), "already")


func test_delete_moves_a_worlds_files_to_the_trash_and_no_others() -> void:
	DirAccess.make_dir_absolute(dir + "/trash")
	_save("gone").close()
	for file in ["gone.sqlite-wal", "gone.sqlite.format3.bak", "gone_too.sqlite", "gone_too.sqlite.format3.bak"]:
		_write(file, "")
	var trash := func(path: String) -> Error:
		return DirAccess.rename_absolute(path, ProjectSettings.globalize_path(dir + "/trash").path_join(path.get_file()))
	assert_eq(WorldList.delete(dir, "gone", trash), OK)
	assert_eq(Array(DirAccess.get_files_at(dir)), ["gone_too.sqlite", "gone_too.sqlite.format3.bak"])
	assert_eq(DirAccess.get_files_at(dir + "/trash").size(), 3)


func test_a_delete_with_no_trash_leaves_the_world() -> void:
	_save("kept").close()
	var asked := []
	var no_trash := func(path: String) -> Error:
		asked.append(path)
		return FAILED
	assert_eq(WorldList.delete(dir, "kept", no_trash), FAILED)
	assert_eq(asked.size(), 1)
	assert_true(FileAccess.file_exists(dir + "/kept.sqlite"))
	assert_eq(WorldList.delete(dir, "never_was", no_trash), ERR_FILE_NOT_FOUND)
