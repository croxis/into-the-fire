extends GutTest
## Two processes must never run one saved world: each would overwrite the
## other's autosaves. SaveLock is an SQLite lock on a file beside the save; the
## OS frees it when its process ends, however it ends. The test that matters
## uses a second, real process (fixtures/hold_save.gd): inside one process SQLite
## keeps its own books, so two stores here would not prove the OS lock works.

var dir: String
var path: String
var _other := 0


func before_each() -> void:
	dir = ProjectSettings.globalize_path("user://test_lock_%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(dir)
	path = dir.path_join("w.sqlite")


func after_each() -> void:
	_kill_other()
	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)


func _kill_other() -> void:
	if _other > 0 and OS.is_process_running(_other):
		OS.kill(_other)  # SIGKILL: as a crash, nothing is cleaned up. Waits for its end.
	_other = 0


## Starts a process that opens the world at path; what came of it.
func _open_elsewhere() -> String:
	_other = OS.create_process(OS.get_executable_path(), ["--headless", "--log-file", path + ".log", "--path",
			ProjectSettings.globalize_path("res://"), "-s", "res://tests/unit/fixtures/hold_save.gd", "--", path])
	var answer := path + ".held"
	for i in 600:
		if FileAccess.file_exists(answer) and FileAccess.get_file_as_string(answer) != "":
			return FileAccess.get_file_as_string(answer)
		OS.delay_msec(50)
	return "no answer in 30 s"


func _save_world() -> void:
	var opened := OpenedWorld.open(path)
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.game_name = "Kept"
	assert_eq(WorldSave.save(galaxy, opened.store, 100), OK)
	opened.close()


func test_a_world_another_process_runs_is_refused_until_it_dies() -> void:
	_save_world()
	assert_eq(_open_elsewhere(), "held")

	var opened := OpenedWorld.open(path)
	assert_string_contains(opened.problem, "in use")
	assert_null(opened.store)
	assert_null(opened.saved)

	var listed := WorldList.read(path)
	assert_true(listed.in_use)
	assert_string_contains(listed.problem, "In use")
	assert_eq(listed.game_name, "Kept", "still says which world it is")
	assert_eq(WorldList.delete(dir, "w", func(_p: String) -> Error: return OK), ERR_BUSY)
	assert_true(FileAccess.file_exists(path))

	# --dump-save opens it without the lock: reading beside its server is safe.
	var reader := SqliteSaveStore.new()
	assert_eq(reader.open(path), OK)
	assert_string_contains(SaveDump.text(reader), "Kept")
	reader.close()
	assert_string_contains(OpenedWorld.open(path).problem, "in use", "looking didn't free it")

	_kill_other()
	assert_false(WorldList.read(path).in_use, "a crash leaves no lock")
	opened = OpenedWorld.open(path)
	assert_eq(opened.problem, "")
	assert_eq(opened.saved.game_name, "Kept")
	opened.close()


func test_a_world_open_here_is_refused_elsewhere_even_after_listing_it() -> void:
	_save_world()
	var opened := OpenedWorld.open(path)
	# On Linux and macOS, closing any handle on a locked file drops its
	# process's lock: the host's own Load Game page must not do that.
	assert_true(WorldList.in_dir(dir)[0].in_use)
	assert_string_contains(_open_elsewhere(), "refused")
	opened.close()


func test_closing_frees_it() -> void:
	var opened := OpenedWorld.open(path)
	assert_true(SaveLock.is_held(path))
	assert_string_contains(OpenedWorld.open(path).problem, "in use", "in one process too")
	opened.close()
	assert_false(SaveLock.is_held(path))
	assert_eq(FileAccess.get_file_as_bytes(path + SaveLock.SUFFIX).size(), 0, "nothing is ever written in it")


func test_a_store_dropped_without_closing_frees_it() -> void:
	var store := SqliteSaveStore.new()
	assert_eq(store.open(path, true), OK)
	store = null
	assert_false(SaveLock.is_held(path))


func test_a_refused_world_frees_it() -> void:
	var store := SqliteSaveStore.new()
	store.open(path)
	store.set_version(WorldSave.FORMAT_VERSION + 1)
	store.close()
	assert_string_contains(OpenedWorld.open(path).problem, "newer")
	assert_false(SaveLock.is_held(path))


func test_asking_makes_no_file() -> void:
	assert_false(SaveLock.is_held(path))
	assert_eq(DirAccess.get_files_at(dir).size(), 0)


func test_a_lock_that_cannot_be_made_is_not_called_in_use() -> void:
	assert_eq(SaveLock.new().take(dir.path_join("nowhere/w.sqlite")), ERR_CANT_OPEN)


func test_deleting_takes_the_lock_file_along() -> void:
	_save_world()
	var gone := func(file: String) -> Error: return DirAccess.remove_absolute(file)
	assert_eq(WorldList.delete(dir, "w", gone), OK)
	assert_eq(DirAccess.get_files_at(dir).size(), 0)
