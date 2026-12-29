class_name LoadGamePage
extends VBoxContainer
## The main menu's Load Game page (#43; owner, 2026-12-21): the saved worlds in
## the save folder (WorldList) with name, game type and when last played, the
## ones that can't be loaded greyed with why, and Continue and Delete (asks
## first; to the system's trash). Built in code, as the keybinding screen is.

## Host [param world] again, playing as [param player_name].
signal continue_game(world: String, player_name: String, port: int, server_password: String, player_password: String)

const MenuTheme := preload("res://ui/menu_theme.tres")
const FONT_SIZE := 32

## The folder of world saves (LaunchOptions.worlds_dir), set by entry.
var dir := LaunchOptions.DEFAULT_SAVE_DIR
## The world being hosted here now, if any: neither continued nor deleted.
var playing := ""
## Moves a file to the trash (WorldList.delete); tests put another here.
var to_trash := Callable(OS, &"move_to_trash")

var list := Tree.new()
## Why the chosen world can't be continued, or what went wrong.
var message := Label.new()
var port := LineEdit.new()
var callsign := LineEdit.new()
var server_password := LineEdit.new()
var player_password := LineEdit.new()
var continue_button := Button.new()
var delete_button := Button.new()
var confirm := ConfirmationDialog.new()


func _init() -> void:
	name = "LoadGamePage"
	theme = MenuTheme
	list.columns = 3
	list.hide_root = true
	list.select_mode = Tree.SELECT_ROW
	list.column_titles_visible = true
	list.custom_minimum_size = Vector2(1150, 340)
	list.add_theme_font_size_override("font_size", FONT_SIZE)
	list.add_theme_font_size_override("title_button_font_size", FONT_SIZE)
	for column in 3:
		list.set_column_title(column, ["World", "Game Type", "Last Played"][column])
		list.set_column_title_alignment(column, HORIZONTAL_ALIGNMENT_LEFT)
		list.set_column_expand_ratio(column, [4, 2, 3][column])
		list.set_column_clip_content(column, true)
	list.item_selected.connect(_show_choice)
	list.item_activated.connect(_on_continue)  # Double click, Enter.
	add_child(list)
	message.custom_minimum_size = Vector2(1150, 0)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.add_theme_font_override("font", ThemeDB.fallback_font)  # The menu's has no commas or brackets.
	message.add_theme_font_size_override("font_size", 26)
	add_child(message)
	var grid := GridContainer.new()
	grid.columns = 4
	add_child(grid)
	for field: Array in [["Callsign", callsign], ["Player Pass", player_password], ["Port", port],
			["Server Pass", server_password]]:
		var label := Label.new()
		label.text = field[0]
		label.add_theme_font_size_override("font_size", FONT_SIZE)
		grid.add_child(label)
		var edit: LineEdit = field[1]
		edit.add_theme_font_size_override("font_size", FONT_SIZE)
		edit.custom_minimum_size.x = 340
		grid.add_child(edit)
	for field: LineEdit in [server_password, player_password]:
		PasswordReveal.attach(field)
	var buttons := HBoxContainer.new()
	add_child(buttons)
	for button: Button in [continue_button, delete_button]:
		button.add_theme_font_size_override("font_size", 48)
		buttons.add_child(button)
	continue_button.text = "Continue"
	continue_button.pressed.connect(_on_continue)
	delete_button.text = "Delete"
	delete_button.pressed.connect(_on_delete)
	confirm.title = "Delete World"
	confirm.ok_button_text = "Delete"
	confirm.dialog_autowrap = true
	confirm.min_size = Vector2i(700, 200)
	confirm.theme = ThemeDB.get_default_theme()  # Readable, as the game's other dialogs are.
	confirm.confirmed.connect(_on_delete_confirmed)
	add_child(confirm)


## Reads the folder again, keeping the choice (else the last world played that
## can be continued).
func refresh() -> void:
	var before := chosen()
	list.clear()
	var root := list.create_item()
	for world in WorldList.in_dir(dir):
		if world.world == playing:
			world.problem = "You are playing it now"
		var row := list.create_item(root)
		row.set_metadata(0, world)
		row.set_text(0, title_of(world))
		row.set_text(1, world.game_type)
		row.set_text(2, played_text(world.last_played))
		for column in 3:
			row.set_tooltip_text(column, world.problem if world.problem else row.get_text(column))
			if world.problem:
				row.set_custom_color(column, Color(1, 1, 1, 0.4))
		if before and before.world == world.world:
			row.select(0)
	if chosen() == null and root.get_first_child():
		var playable := root.get_children().filter(
				func(row: TreeItem) -> bool: return row.get_metadata(0).problem == "")
		(playable[0] if playable else root.get_first_child()).select(0)
	_show_choice()


## The world chosen in the list, or null.
func chosen() -> WorldList.Entry:
	var row := list.get_selected()
	return row.get_metadata(0) if row else null


## Its game's name, with its save's name where that isn't plain from it (a
## dedicated server's --game and --world may differ). With a dash: the menu's
## font has no brackets.
static func title_of(world: WorldList.Entry) -> String:
	if world.game_name.is_empty():
		return world.world
	if WorldList.name_for(world.game_name) == world.world:
		return world.game_name
	return "%s - %s" % [world.game_name, world.world]


## [param unix] seconds as this machine's date and time.
static func played_text(unix: int) -> String:
	var local := unix + int(Time.get_time_zone_from_system().bias) * 60
	return Time.get_datetime_string_from_unix_time(local, true).left(16)


func _show_choice() -> void:
	var world := chosen()
	continue_button.disabled = world == null or world.problem != ""
	delete_button.disabled = world == null or world.world == playing or world.in_use
	message.text = "No saved worlds yet: start one with New Game." if world == null else world.problem


func _on_continue() -> void:
	var world := chosen()
	if world == null or world.problem:
		return
	if not port.text.is_valid_int() or int(port.text) < 1 or int(port.text) > 65535:
		message.text = "The port must be a number from 1 to 65535."
		return
	if callsign.text.is_empty():
		message.text = "Enter a callsign."
		return
	continue_game.emit(world.world, callsign.text, int(port.text), server_password.text, player_password.text)


func _on_delete() -> void:
	var world := chosen()
	if world == null or world.world == playing or world.in_use:
		return
	confirm.set_meta(&"world", world.world)
	confirm.dialog_text = "Move the world \"%s\" and its backups to the trash?" % title_of(world)
	if world.unclean:
		confirm.dialog_text += "\n\nIt wasn't closed properly: the server or game running it stopped suddenly."
	confirm.popup_centered()


## The world asked about, whatever is chosen by now.
func _on_delete_confirmed() -> void:
	var world: String = confirm.get_meta(&"world")
	var err := WorldList.delete(dir, world, to_trash)
	refresh()
	if err == ERR_BUSY:  # Started since the list was read.
		message.text = "\"%s\" was not deleted. In use: a server or game on this machine is running it." % world
	elif err != OK:
		message.text = "\"%s\" could not be moved to the trash: %s." % [world, error_string(err)]
	else:
		Log.log(["Moved the world ", world, " to the trash"], Log.MessageType.INFO)
