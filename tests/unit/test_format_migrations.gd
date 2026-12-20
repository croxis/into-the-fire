extends GutTest
## Saves slice 5 (#40): format migrations, ordered steps keyed by the save's
## format version. Fake steps on in-memory SQLite test the runner; the last
## tests run the game's own steps on a format 1 save.

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)


func after_each() -> void:
	store.close()


## A format 1 save of a made-up layout: one ship row with a `hp` column.
func _old_save() -> void:
	assert_eq(store.transaction([["CREATE TABLE ships (id BIGINT PRIMARY KEY, hp BIGINT)"],
			["INSERT INTO ships (id, hp) VALUES (7, 40)"], store.version_statement(1)]), OK)


## 1 -> 2: `hp` becomes `hull`.
func _rename_step() -> Dictionary:
	return {to = 2, name = "hp is hull", statements = func(_s: SaveStore) -> Array:
		return [["ALTER TABLE ships RENAME COLUMN hp TO hull"]]}


func test_a_step_runs_and_stamps_its_version() -> void:
	_old_save()
	assert_eq(FormatMigrations.migrate(store, [_rename_step()]), OK)
	assert_eq(store.get_version(), 2)
	assert_eq(store.query("SELECT id, hull FROM ships"), [{"id": 7, "hull": 40}])


func test_a_failed_step_changes_nothing_and_stops_the_rest() -> void:
	_old_save()
	var broken := {to = 2, name = "broken", statements = func(_s: SaveStore) -> Array:
		return [["ALTER TABLE ships RENAME COLUMN hp TO hull"], ["ALTER TABLE no_such_table ADD COLUMN x BIGINT"]]}
	var after := {to = 3, name = "never reached", statements = func(_s: SaveStore) -> Array:
		return [["CREATE TABLE later (id BIGINT PRIMARY KEY)"]]}
	assert_ne(FormatMigrations.migrate(store, [broken, after]), OK)
	assert_engine_error("SQL error")
	assert_push_error("format step 2 (broken)", "the failing step is named")
	assert_eq(store.get_version(), 1, "still the old format")
	assert_eq(store.query("SELECT id, hp FROM ships"), [{"id": 7, "hp": 40}], "the rename rolled back")
	assert_false(store.has_table("later"))


func test_a_current_save_runs_no_step() -> void:
	_old_save()
	assert_eq(FormatMigrations.migrate(store, [_rename_step()]), OK)
	var ran := []
	var spy := {to = 2, name = "spy", statements = func(_s: SaveStore) -> Array:
		ran.append(true)
		return []}
	assert_eq(FormatMigrations.migrate(store, [spy]), OK)
	assert_eq(ran, [], "format 2 already: step 2 is not run again")


func test_steps_run_in_order_one_format_at_a_time() -> void:
	_old_save()
	var seen := []
	var add_shields := {to = 3, name = "shields", statements = func(s: SaveStore) -> Array:
		seen.append(s.get_version())
		return [["ALTER TABLE ships ADD COLUMN shields BIGINT"]]}
	assert_eq(FormatMigrations.migrate(store, [_rename_step(), add_shields]), OK)
	assert_eq(seen, [2], "step 3 sees the save at format 2")
	assert_eq(store.get_version(), 3)
	assert_eq(store.query("SELECT id, hull, shields FROM ships"), [{"id": 7, "hull": 40, "shields": null}])


func test_the_save_is_copied_before_its_first_step() -> void:
	var dir := "user://test_format_migrations"
	DirAccess.make_dir_recursive_absolute(dir)
	var backup := dir + "/world.sqlite.format1.bak"
	DirAccess.remove_absolute(backup)
	_old_save()
	assert_eq(FormatMigrations.migrate(store, [_rename_step()], dir + "/world.sqlite"), OK)
	var copy := SqliteSaveStore.new()
	assert_eq(copy.open(backup), OK)
	assert_eq(copy.get_version(), 1, "the copy is the save as it was")
	assert_eq(copy.query("SELECT id, hp FROM ships"), [{"id": 7, "hp": 40}])
	copy.close()
	DirAccess.remove_absolute(backup)


func test_no_copy_when_no_step_runs() -> void:
	var dir := "user://test_format_migrations"
	DirAccess.make_dir_recursive_absolute(dir)
	_old_save()
	assert_eq(FormatMigrations.migrate(store, [], dir + "/current.sqlite"), OK)
	assert_false(FileAccess.file_exists(dir + "/current.sqlite.format1.bak"))


func test_the_game_steps_go_one_format_at_a_time_up_to_the_current_one() -> void:
	var expected := 2
	for step: Dictionary in FormatMigrations.steps():
		assert_eq(step.to, expected, "no gap or repeat before %s" % step.name)
		expected += 1
	assert_eq(expected - 1, WorldSave.FORMAT_VERSION, "the last step is this game's format")


func test_a_failed_copy_migrates_nothing() -> void:
	_old_save()
	assert_ne(FormatMigrations.migrate(store, [_rename_step()], "user://no_such_folder/x/world.sqlite"), OK)
	assert_engine_error("SQL error")
	assert_push_error("could not copy the save")
	assert_eq(store.get_version(), 1)
	assert_eq(store.query("SELECT id, hp FROM ships"), [{"id": 7, "hp": 40}])
