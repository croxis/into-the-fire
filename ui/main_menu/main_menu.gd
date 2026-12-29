extends Control

signal join_game(ip, port: int, player_name: String, server_password: String, player_password: String)
signal new_game(game_name: String, player_name: String, port: int, server_password: String, player_password: String, scenario_id: StringName)

## The Game Type remembered between games (PlayerConfig).
const SCENARIO_SECTION := "player"
const SCENARIO_KEY := "scenario"
const GAME_TYPE := "HBoxContainer/VBoxContainerOption/VBoxContainerNew/GridContainer/LineEditGameType"
signal set_resolution(resolution: Vector2i)
signal set_taa(status: bool)
signal set_msaa(status: int)
signal set_ssaa(status: bool)

var _keybindings_screen: Control
## Saved worlds (#43): entry gives it the save folder and hears its Continue.
var load_page: LoadGamePage
## --no-save: New Game's form says that no world is saved. Set by entry.
var no_save := false:
	set(value):
		no_save = value
		_show_unsaved_note()
## Under New Game's form: that the world won't be kept in saves.
var _unsaved_note := Label.new()
## The password fields, each moved into a row with its eye (PasswordReveal).
@onready var _new_server_pass: LineEdit = $HBoxContainer/VBoxContainerOption/VBoxContainerNew/GridContainer/LineEditServerPass
@onready var _new_player_pass: LineEdit = $HBoxContainer/VBoxContainerOption/VBoxContainerNew/GridContainer/LineEditPlayerPass
@onready var _join_server_pass: LineEdit = $HBoxContainer/VBoxContainerOption/VBoxContainerJoin/GridContainer/LineEditServerPass
@onready var _join_player_pass: LineEdit = $HBoxContainer/VBoxContainerOption/VBoxContainerJoin/GridContainer/LineEditPlayerPass
const NEW_PAGE := "HBoxContainer/VBoxContainerOption/VBoxContainerNew"
const GAME_NAME := NEW_PAGE + "/GridContainer/LineEditGameName"


func _ready():
	var player_name := ""
	if OS.has_environment("USERNAME"):
		player_name = OS.get_environment("USERNAME")
	else:
		var desktop_path = OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP).replace("\\", "/").split("/")
		player_name = desktop_path[desktop_path.size() - 2]

	$HBoxContainer/VBoxContainerOption/VBoxContainerNew/GridContainer/LineEditCallsign.text = PlayerConfig.get_config("player", "name", player_name)
	$HBoxContainer/VBoxContainerOption/VBoxContainerJoin/GridContainer/LineEditCallsign.text = PlayerConfig.get_config("player", "name", player_name)
	
	$HBoxContainer/VBoxContainerOption/VBoxContainerJoin/GridContainer/LineEditIP.text = PlayerConfig.get_config("player", "ip", "127.0.0.1")
	$HBoxContainer/VBoxContainerOption/VBoxContainerJoin/GridContainer/LineEditPort.text = str(PlayerConfig.get_config("player", "port", 2258))
	# Remembered by network.gd once a join with this password succeeds.
	_join_server_pass.text = str(PlayerConfig.get_config("player", "server_password", ""))
	$HBoxContainer/VBoxContainerOption/VBoxContainerNew/GridContainer/LineEditPort.text = str(PlayerConfig.get_config("player", "port", 2258))
	
	var resolution := Vector2i(PlayerConfig.get_config("graphics", "resolution_x", 0), PlayerConfig.get_config("graphics", "resolution_y", 0))
	set_resolution.emit(resolution)
	for i in range(0, $HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButton.item_count):
		var text = $HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButton.get_item_text(i)
		if text.begins_with(str(resolution.x) + "x" + str(resolution.y)):
			$HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButton.select(i)
			break
	
	#Disabled due to crashes when setting before everything is ready
	#DisplayServer.window_set_vsync_mode(config.get_value("graphics", "vsync"))
	$HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButtonVSync.select(PlayerConfig.get_config("graphics", "vsync", 0))
	
	DisplayServer.window_set_mode(PlayerConfig.get_config("graphics", "windowed", 0))
	var window_mode_button := $HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButtonWindowMode
	window_mode_button.select(_item_index_for_id(window_mode_button, PlayerConfig.get_config("graphics", "windowed", 0)))
	
	set_taa.emit(PlayerConfig.get_config("graphics", "taa", 0))
	$HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/CheckButtonTAA.button_pressed = PlayerConfig.get_config("graphics", "taa", 0)
	
	set_msaa.emit(PlayerConfig.get_config("graphics", "msaa", 0))
	$HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButtonMSAA.select(PlayerConfig.get_config("graphics", "msaa", 0))

	$HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/CheckButtonVR.set_pressed_no_signal(_xr_running())
	($HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButtonShadows as OptionButton) \
			.select(ShadowSettings.quality())
	_fill_vortex_styles()
	_fill_hyperspace_options()
	($HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/CheckButtonFlightAssist as CheckButton) \
			.set_pressed_no_signal(LaunchAssist.wanted())
	($HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/CheckButtonShowHelp as CheckButton) \
			.set_pressed_no_signal(HelpProgress.wanted())
	_fill_game_types()
	_add_load_page()
	for field: LineEdit in [_new_server_pass, _new_player_pass, _join_server_pass, _join_player_pass]:
		PasswordReveal.attach(field)
	add_child(ControllerDefaults.new())
	add_to_group(RadialMenu.MENU_GROUP)
	$"HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/Set Keybindings".pressed.connect(
			_on_set_keybindings_pressed)


## Shows the keybinding screen over the menu. Built on first use and kept, so the
## page and layout choice survive closing it.
func _on_set_keybindings_pressed() -> void:
	if _keybindings_screen == null:
		_keybindings_screen = _make_keybindings_screen()
		add_child(_keybindings_screen)
	_keybindings_screen.visible = true


func _make_keybindings_screen() -> Control:
	var screen := Control.new()
	screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.04, 0.06, 0.985)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.add_child(dim)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 40)
	screen.add_child(margin)
	var column := VBoxContainer.new()
	margin.add_child(column)
	var bindings := DeviceBindingsMenu.new()
	bindings.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(bindings)
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(screen.hide)
	column.add_child(back)
	return screen


func _unhandled_input(event: InputEvent) -> void:
	if _keybindings_screen and _keybindings_screen.visible and event.is_action_pressed(&"ui_cancel"):
		_keybindings_screen.hide()
		get_viewport().set_input_as_handled()


func close_all() -> void:
	for child in get_node("HBoxContainer/VBoxContainerOption").get_children():
		child.visible = false


func _on_button_new_game_pressed():
	close_all()
	suggest_free_name()
	$HBoxContainer/VBoxContainerOption/VBoxContainerNew.visible = true


func _on_button_load_game_pressed() -> void:
	close_all()
	load_page.refresh()
	load_page.visible = true


## The Load Game page, its button, and New Game's note about saving.
func _add_load_page() -> void:
	load_page = LoadGamePage.new()
	load_page.visible = false
	load_page.callsign.text = PlayerConfig.get_config("player", "name", get_node(NEW_PAGE + "/GridContainer/LineEditCallsign").text)
	load_page.port.text = str(PlayerConfig.get_config("player", "port", 2258))
	load_page.continue_game.connect(func(_world: String, player_name: String, port: int, _s: String, _p: String) -> void:
			PlayerConfig.set_config("player", "name", player_name)
			PlayerConfig.set_config("player", "port", port))
	$HBoxContainer/VBoxContainerOption.add_child(load_page)
	$HBoxContainer/VBoxContainerMain/ButtonLoadGame.pressed.connect(_on_button_load_game_pressed)
	_unsaved_note.theme = LoadGamePage.MenuTheme
	_unsaved_note.add_theme_font_size_override("font_size", LoadGamePage.FONT_SIZE)
	var page := get_node(NEW_PAGE)
	page.add_child(_unsaved_note)
	page.move_child(_unsaved_note, 1)  # Between the form and its button.
	(get_node(GAME_TYPE) as OptionButton).item_selected.connect(func(_index: int) -> void: _show_unsaved_note())
	_show_unsaved_note()


func _show_unsaved_note() -> void:
	if no_save:
		_unsaved_note.text = "Started with --no-save: this world won't be saved."
	else:
		_unsaved_note.text = "" if Galaxy.scenario_saved(chosen_scenario()) \
				else "This game type starts fresh every time: it isn't saved."
	_unsaved_note.visible = _unsaved_note.text != ""


## A new world's save is named after its game, so New Game opens on a name
## no saved world has ("default", "default 2").
func suggest_free_name() -> void:
	var field: LineEdit = get_node(GAME_NAME)
	field.text = WorldList.free_name(load_page.dir, field.text)


func _on_button_join_game_pressed():
	close_all()
	$HBoxContainer/VBoxContainerOption/VBoxContainerJoin.visible = true


func _on_button_options_pressed():
	close_all()
	$HBoxContainer/VBoxContainerOption/VBoxContainerOption.visible = true


func _on_button_exit_desktop_pressed():
	get_tree().quit()


func _on_button_new_server_pressed():
	var game_name = $HBoxContainer/VBoxContainerOption/VBoxContainerNew/GridContainer/LineEditGameName.text
	var port_string = $HBoxContainer/VBoxContainerOption/VBoxContainerNew/GridContainer/LineEditPort.text
	if not port_string.is_valid_int():
		print_debug(port_string, " is not a valid port")
		return
	var port = port_string.to_int()
	if not (port >= 1 and port <= 65535):
		print_debug("Error: ", port_string, " Not Valid Port")
		return
	var new_player_name = $HBoxContainer/VBoxContainerOption/VBoxContainerNew/GridContainer/LineEditCallsign.text
	if new_player_name == "":
		print_debug("Error: Not valid player name")
		return
	var server_pass = _new_server_pass.text
	var player_pass = _new_player_pass.text
	PlayerConfig.set_config("player", "name", new_player_name)
	PlayerConfig.set_config("player", "port", port)
	var scenario_id := chosen_scenario()
	PlayerConfig.set_config(SCENARIO_SECTION, SCENARIO_KEY, str(scenario_id))
	new_game.emit(game_name, new_player_name, port, server_pass, player_pass, scenario_id)


func _on_button_join_server_pressed():
	var ip = $HBoxContainer/VBoxContainerOption/VBoxContainerJoin/GridContainer/LineEditIP.text
	var port_string = $HBoxContainer/VBoxContainerOption/VBoxContainerJoin/GridContainer/LineEditPort.text
	if not port_string.is_valid_int():
		print(port_string, " is not a valid port")
		return
	var port = port_string.to_int()
	if not (port >= 1 and port <= 65535):
		print("Error: ", port_string, " Not Valid Port")
		return
	var new_player_name = $HBoxContainer/VBoxContainerOption/VBoxContainerJoin/GridContainer/LineEditCallsign.text
	if new_player_name == "":
		print("Error: Not valid player name")
		return
	var server_pass = _join_server_pass.text
	var player_pass = _join_player_pass.text
	PlayerConfig.set_config("player", "name", new_player_name)
	PlayerConfig.set_config("player", "ip", ip)
	PlayerConfig.set_config("player", "port", port)
	join_game.emit(ip, port, new_player_name, server_pass, player_pass)


func _on_option_button_item_selected(index):
	print_debug($HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButton.get_item_text(index))
	var resolution := Vector2i(0, 0)
	if index == 0:
		resolution = Vector2i(0, 0)
	elif index == 1:
		resolution = Vector2i(1280, 800)
	elif index == 2:
		resolution = Vector2i(1920, 1080)
	elif index == 3:
		resolution = Vector2i(2560, 1440)
	
	PlayerConfig.set_config("graphics", "resolution_x", resolution.x)
	PlayerConfig.set_config("graphics", "resolution_y", resolution.y)
	set_resolution.emit(resolution)


func _on_option_button_v_sync_item_selected(index):
	print_debug("Setting vsync mode: ", index)
	PlayerConfig.set_config("graphics", "vsync", index)
	DisplayServer.window_set_vsync_mode(index)


func _on_option_button_window_mode_item_selected(index):
	# The items carry window-mode IDs (0, 3, 4), not positions: save the ID.
	var button := $HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButtonWindowMode
	var mode: int = button.get_item_id(index)
	print_debug("Setting window mode: ", mode)
	PlayerConfig.set_config("graphics", "windowed", mode)
	DisplayServer.window_set_mode(mode)


## The position of the item whose ID is mode, or 0 if none.
func _item_index_for_id(button: OptionButton, mode: int) -> int:
	for i in button.item_count:
		if button.get_item_id(i) == mode:
			return i
	return 0


func _on_check_button_taa_toggled(button_pressed):
	print_debug("Set tta: ", button_pressed)
	PlayerConfig.set_config("graphics", "taa", button_pressed)
	set_taa.emit(button_pressed)


func _on_option_button_msaa_item_selected(index):
	print_debug("Set msaa: ", index)
	PlayerConfig.set_config("graphics", "msaa", index)
	set_msaa.emit(index)


## Shadows (ShadowSettings): the items are in ShadowSettings.Quality's order.
func _on_option_button_shadows_item_selected(index: int) -> void:
	ShadowSettings.set_quality(index as ShadowSettings.Quality)


## Jump vortex style (owner, 2026-12-05): one entry per vortex_style content ID,
## its ID kept as the item's metadata. Shows on vortices that open afterwards.
func _fill_vortex_styles() -> void:
	var button: OptionButton = $HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButtonVortexStyle
	button.clear()
	var chosen := VortexVisual.chosen_style()
	for choice in VortexVisual.style_choices():
		button.add_item(choice[1])
		button.set_item_metadata(button.item_count - 1, choice[0])
		if choice[0] == chosen:
			button.select(button.item_count - 1)


func _on_option_button_vortex_style_item_selected(index: int) -> void:
	var button: OptionButton = $HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButtonVortexStyle
	PlayerConfig.set_config(VortexVisual.SETTING_SECTION, VortexVisual.SETTING_KEY, str(button.get_item_metadata(index)))


## Hyperspace's look (owner, 2026-12-05): its style (one entry per
## hyperspace_style content ID, kept as the item's metadata), quality preset
## and reduced flashes. Shown at once: the menu is open during play.
func _fill_hyperspace_options() -> void:
	var grid := $HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer
	var styles: OptionButton = grid.get_node("OptionButtonHyperspaceStyle")
	styles.clear()
	var chosen := HyperspaceVisual.chosen_style()
	for choice in HyperspaceVisual.style_choices():
		styles.add_item(choice[1])
		styles.set_item_metadata(styles.item_count - 1, choice[0])
		if choice[0] == chosen:
			styles.select(styles.item_count - 1)
	(grid.get_node("OptionButtonHyperspaceQuality") as OptionButton).select(HyperspaceVisual.chosen_quality())
	(grid.get_node("CheckButtonReduceFlashes") as CheckButton).set_pressed_no_signal(HyperspaceVisual.reduce_flashes())


func _on_option_button_hyperspace_style_item_selected(index: int) -> void:
	var styles: OptionButton = $HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButtonHyperspaceStyle
	_set_hyperspace(HyperspaceVisual.SETTING_KEY, str(styles.get_item_metadata(index)))


func _on_option_button_hyperspace_quality_item_selected(index: int) -> void:
	_set_hyperspace(HyperspaceVisual.QUALITY_KEY, index)


## Reduce Flashes is every flashing effect's (FlashSettings), hyperspace's too.
func _on_check_button_reduce_flashes_toggled(button_pressed: bool) -> void:
	FlashSettings.set_reduced(button_pressed)
	if is_inside_tree():
		get_tree().call_group(HyperspaceVisual.GROUP, &"refresh")


## Autospin and autobreak on after a launch (LaunchAssist); from the next launch.
func _on_check_button_flight_assist_toggled(button_pressed: bool) -> void:
	LaunchAssist.set_wanted(button_pressed)


## The help panel for new players (HelpPanel); turned on again, it starts over.
func _on_check_button_show_help_toggled(button_pressed: bool) -> void:
	HelpProgress.set_wanted(button_pressed)


func _set_hyperspace(key: String, value: Variant) -> void:
	PlayerConfig.set_config(HyperspaceVisual.SETTING_SECTION, key, value)
	if is_inside_tree():
		get_tree().call_group(HyperspaceVisual.GROUP, &"refresh")


## VR mode. OpenXR can only start with the engine, so switching restarts the
## game with Godot's --xr-mode flag added or left out (LaunchOptions.restart_args).
func _on_check_button_vr_toggled(button_pressed: bool) -> void:
	if button_pressed == _xr_running():
		return
	var args := LaunchOptions.restart_args(OS.get_cmdline_args(), button_pressed,
			ProjectSettings.globalize_path("res://"), not OS.has_feature("editor"))
	Log.log(["Restarting with VR ", "on" if button_pressed else "off", ": ", args], Log.MessageType.INFO)
	OS.set_restart_on_exit(true, args)
	get_tree().quit()


static func _xr_running() -> bool:
	var xr := XRServer.find_interface("OpenXR")
	return xr != null and xr.is_initialized()


## Game Type (owner, 2026-12-06): which scenario a host starts from, one entry
## per scenario in the content (ScenarioLoader.choices), its ID kept as the
## item's metadata. Shows the last one hosted, else Galaxy's default.
func _fill_game_types() -> void:
	var button: OptionButton = get_node(GAME_TYPE)
	button.clear()
	var last := StringName(str(PlayerConfig.get_config(SCENARIO_SECTION, SCENARIO_KEY, "")))
	for choice in ScenarioLoader.choices(Content.registry):
		button.add_item(choice[1])
		button.set_item_metadata(button.item_count - 1, choice[0])
		if choice[0] == last or (button.selected == -1 and choice[0] == Galaxy.DEFAULT_SCENARIO):
			button.select(button.item_count - 1)


## The scenario chosen under Game Type, or Galaxy's default when none is.
func chosen_scenario() -> StringName:
	var button: OptionButton = get_node(GAME_TYPE)
	if button.selected == -1:
		return Galaxy.DEFAULT_SCENARIO
	return StringName(str(button.get_item_metadata(button.selected)))
