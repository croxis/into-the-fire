extends GutTest
## Saves slice 8 (#43): the main menu's Load Game page and New Game's names.

var dir: String
var page: LoadGamePage


func before_each() -> void:
	dir = "user://test_load_page_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	page = LoadGamePage.new()
	page.dir = dir
	page.port.text = "2258"
	page.callsign.text = "Ivanova"
	add_child_autofree(page)


func after_each() -> void:
	for file in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(file))
	DirAccess.remove_absolute(dir)


func _save(world: String, game_name: String, saved_unix: int, scenario := "b5:sandbox") -> void:
	var store := SqliteSaveStore.new()
	assert_eq(store.open(dir.path_join(world + ".sqlite")), OK)
	assert_eq(store.transaction([[WorldSave.SCHEMA[0]],
			["INSERT INTO meta (singleton, game_name, scenario_id, world_seed, tick, tickrate, saved_unix)"
			+ " VALUES (1, ?, ?, 5, 5000, 60, ?)", [game_name, scenario, saved_unix]],
			store.version_statement(WorldSave.FORMAT_VERSION)]), OK)
	store.close()


func _choose(world: String) -> void:
	var row := page.list.get_root().get_first_child()
	while row and (row.get_metadata(0) as WorldList.Entry).world != world:
		row = row.get_next()
	row.select(0)


func test_no_worlds_says_where_to_start() -> void:
	page.refresh()
	assert_string_contains(page.message.text, "New Game")
	assert_true(page.continue_button.disabled)
	assert_true(page.delete_button.disabled)


func test_the_last_played_is_chosen_and_continue_asks_for_it() -> void:
	_save("old", "old", 1000)
	_save("My_World", "My World", 2000)
	_save("modded", "Modded", 3000, "narn:war")  # Newer, but can't be continued.
	page.refresh()
	assert_eq(page.chosen().world, "My_World")
	watch_signals(page)
	page.continue_button.pressed.emit()
	assert_signal_emitted_with_parameters(page, "continue_game", ["My_World", "Ivanova", 2258, "", ""])


func test_a_bad_port_or_no_callsign_is_not_hosted() -> void:
	_save("w", "w", 1000)
	page.refresh()
	watch_signals(page)
	page.port.text = "99999"
	page.continue_button.pressed.emit()
	page.port.text = "2258"
	page.callsign.text = ""
	page.continue_button.pressed.emit()
	assert_signal_not_emitted(page, "continue_game")
	assert_string_contains(page.message.text, "callsign")


func test_a_world_that_cannot_load_shows_why_and_can_only_be_deleted() -> void:
	_save("modded", "Modded", 1000, "narn:war")
	page.refresh()
	assert_true(page.continue_button.disabled)
	assert_false(page.delete_button.disabled)
	assert_string_contains(page.message.text, "narn")
	watch_signals(page)
	page.list.item_activated.emit()  # A double click.
	assert_signal_not_emitted(page, "continue_game")


func test_the_world_being_played_is_left_alone() -> void:
	_save("w", "w", 1000)
	page.playing = "w"
	page.refresh()
	assert_true(page.continue_button.disabled)
	assert_true(page.delete_button.disabled)


func test_a_world_in_use_says_so_and_can_be_neither_continued_nor_deleted() -> void:
	_save("w", "w", 1000)
	var lock := SaveLock.new()
	assert_eq(lock.take(dir.path_join("w.sqlite")), OK)
	page.refresh()
	assert_true(page.continue_button.disabled)
	assert_true(page.delete_button.disabled)
	assert_string_contains(page.message.text, "In use")
	lock.release()
	page.refresh()
	assert_false(page.continue_button.disabled)


func test_a_world_put_in_use_while_delete_asks_is_kept() -> void:
	_save("w", "w", 1000)
	page.to_trash = func(path: String) -> Error: return DirAccess.remove_absolute(path)
	page.refresh()
	page.delete_button.pressed.emit()
	var lock := SaveLock.new()
	lock.take(dir.path_join("w.sqlite"))
	page.confirm.confirmed.emit()
	page.confirm.hide()
	assert_true(FileAccess.file_exists(dir + "/w.sqlite"))
	assert_string_contains(page.message.text, "In use")
	lock.release()


func test_delete_asks_first_and_takes_the_world_asked_about() -> void:
	_save("a", "a", 1000)
	_save("b", "b", 2000)
	page.to_trash = func(path: String) -> Error: return DirAccess.remove_absolute(path)
	page.refresh()
	_choose("a")
	page.delete_button.pressed.emit()
	assert_true(FileAccess.file_exists(dir + "/a.sqlite"), "nothing until confirmed")
	assert_string_contains(page.confirm.dialog_text, "\"a\"")
	_choose("b")
	page.confirm.confirmed.emit()
	page.confirm.hide()
	assert_false(FileAccess.file_exists(dir + "/a.sqlite"))
	assert_true(FileAccess.file_exists(dir + "/b.sqlite"))
	assert_eq(page.chosen().world, "b")


func test_a_failed_delete_says_so() -> void:
	_save("a", "a", 1000)
	page.to_trash = func(_path: String) -> Error: return FAILED
	page.refresh()
	page.delete_button.pressed.emit()
	page.confirm.confirmed.emit()
	page.confirm.hide()
	assert_string_contains(page.message.text, "could not be moved")
	assert_eq(page.chosen().world, "a", "still listed")


func test_a_save_named_unlike_its_game_shows_both() -> void:
	var w := WorldList.Entry.new()
	w.world = "epsilon_3"
	w.game_name = "Epsilon"
	assert_eq(LoadGamePage.title_of(w), "Epsilon - epsilon_3")
	w.world = "Epsilon"
	assert_eq(LoadGamePage.title_of(w), "Epsilon")


func test_new_game_opens_on_a_free_name_and_says_what_is_not_saved() -> void:
	_save("default", "default", 1000)
	# Not added to the tree: its _ready applies window settings.
	var menu: Control = load("res://ui/main_menu/main_menu.tscn").instantiate()
	menu._fill_game_types()
	menu._add_load_page()
	menu.load_page.dir = dir
	menu._on_button_new_game_pressed()
	assert_eq(menu.get_node(menu.GAME_NAME).text, "default 2")
	var types: OptionButton = menu.get_node(menu.GAME_TYPE)
	for i in types.item_count:
		types.select(i)
		types.item_selected.emit(i)
		assert_eq(menu._unsaved_note.visible, types.get_item_metadata(i) in [&"b5:pve", &"b5:pvp"],
				str(types.get_item_metadata(i)))
	menu.free()


func test_new_game_says_when_no_world_is_saved() -> void:
	# --no-save: whatever the game type.
	var menu: Control = load("res://ui/main_menu/main_menu.tscn").instantiate()
	menu._fill_game_types()
	menu._add_load_page()
	menu.no_save = true
	assert_true(menu._unsaved_note.visible)
	assert_string_contains(menu._unsaved_note.text, "--no-save")
	menu.no_save = false
	assert_eq(menu._unsaved_note.visible, not Galaxy.scenario_saved(menu.chosen_scenario()))
	menu.free()
