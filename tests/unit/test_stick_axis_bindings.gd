extends GutTest
## A flight stick's page: an axis is chosen by the way it moves, and a flight action's two
## directions are bound as one axis.

const AxisTuning := preload("res://ui/options/axis_tuning.gd")
const InputBindings := preload("res://ui/options/input_bindings.gd")
const SCENE := "res://ui/options/scenes/menus/options_menu/input/input_options_menu.tscn"
const STICK := "VKBsim Gladiator EVO R"
const LEVER := JOY_AXIS_RIGHT_X  # Axis 3: the project's throttle.

var _config: ConfigFile
var _menu: Control


func before_each() -> void:
	PlayerConfig.load_config_file()
	_config = ConfigFile.new()
	_config.parse(PlayerConfig.config_file.encode_to_text())
	InputMap.load_from_project_settings()
	_menu = load(SCENE).instantiate()
	var list: InputActionsDeviceTable = _menu.get_node("%InputActionsDeviceTable")
	list.numbered = true
	list.action_group_input_devices = [4, 4] as Array[int]
	list.input_icon_mapper = null
	add_child(_menu)
	await wait_process_frames(2)


func after_each() -> void:
	_menu.free()
	InputMap.load_from_project_settings()
	PlayerConfig.config_file = _config
	PlayerConfig._save_config_file()


func _motion(axis: int, value: float) -> InputEventJoypadMotion:
	var motion := InputEventJoypadMotion.new()
	motion.device = 0
	motion.axis = axis as JoyAxis
	motion.axis_value = value
	return motion


## Opens the entry of [param action], then moves [param axis] through [param values].
func _move(action: StringName, axis: int, values: Array, column := 0) -> void:
	_menu.active_menu._on_button_pressed(action, column)
	var window: Control = _menu.key_assignment_window
	window._start_listening()
	window.delay_timer.stop()
	for value: float in values:
		window._process_input_event(_motion(axis, value))
	await wait_process_frames(2)


## {axis: side} of what [param action] has on a stick.
func _sides(action: StringName) -> Dictionary:
	var sides := {}
	for event in InputMap.action_get_events(action):
		if event is InputEventJoypadMotion:
			sides[int(event.axis)] = signf(event.axis_value)
	return sides


func _text(action: StringName, column := 0) -> String:
	return _menu.active_menu._get_button_by_action(action, column).text


func test_a_lever_pulled_down_from_its_top_is_moving_to_minus() -> void:
	await _move(&"comms", 7, [0.95, 0.9, 0.7, 0.5])
	assert_eq(_sides(&"comms"), {7: -1.0}, "though it is still on its + side")


func test_a_lever_left_off_its_middle_is_not_chosen_by_its_jitter() -> void:
	await _move(&"comms", 7, [0.95, 0.94, 0.96])
	assert_eq(_sides(&"comms"), {})


func test_both_directions_are_one_entry() -> void:
	assert_null(_menu.active_menu._get_button_by_action(&"throttle_forward", 0))
	assert_eq(_text(&"throttle_backward"), "Axis 3")
	assert_eq(_menu.active_menu._get_action_readable_name(&"throttle_backward"), "Throttle (forward / back)")


func test_a_new_axis_gets_both_directions_whichever_way_it_moved() -> void:
	for values: Array in [[0.9, 0.3], [-0.9, -0.3]]:
		await _move(&"throttle_backward", 6, values)
		assert_false(_menu.prompt.visible)
		assert_eq(_sides(&"throttle_backward"), {6: 1.0})
		assert_eq(_sides(&"throttle_forward"), {6: -1.0})
		assert_eq(_text(&"throttle_backward"), "Axis 7")
	PlayerConfig.config_file = null
	InputMap.load_from_project_settings()
	AppSettings.set_inputs_from_config()
	assert_eq(_sides(&"throttle_forward"), {6: -1.0}, "after a restart")


func test_the_same_axis_again_asks_nothing_and_mends_a_lost_direction() -> void:
	InputMap.action_erase_events(&"throttle_forward")
	_menu.refresh()
	assert_eq(_text(&"throttle_backward"), "Axis 3 + only")
	await _move(&"throttle_backward", LEVER, [0.9, 0.3])
	assert_false(_menu.prompt.visible)
	assert_eq(_sides(&"throttle_forward"), {int(LEVER): -1.0})
	assert_eq(_text(&"throttle_backward"), "Axis 3")


func test_a_new_axis_stays_the_way_round_the_old_one_was() -> void:
	InputMap.action_erase_events(&"up_rotation")
	InputMap.action_erase_events(&"down_rotation")
	InputMap.action_add_event(&"up_rotation", _motion(1, -0.6))
	InputMap.action_add_event(&"down_rotation", _motion(1, 0.6))
	_menu.refresh()
	await _move(&"up_rotation", 7, [0.0, 0.5])
	assert_eq(_sides(&"up_rotation"), {7: -1.0})
	assert_eq(_sides(&"down_rotation"), {7: 1.0})


func test_an_axis_in_use_asks_once_and_replace_takes_all_of_it() -> void:
	await _move(&"throttle_backward", 5, [0.0, 0.5])
	assert_true(_menu.prompt.visible)
	assert_string_contains(_menu.prompt.dialog_text, "Axis 6 is already used by Roll (clockwise / counter).")
	assert_eq(_sides(&"throttle_backward"), {int(LEVER): 1.0}, "nothing changes before the answer")
	_menu.prompt.confirmed.emit()
	assert_eq(_sides(&"throttle_backward"), {5: 1.0})
	assert_eq(_sides(&"throttle_forward"), {5: -1.0})
	assert_eq(_sides(&"clock_rotation"), {})
	assert_eq(_sides(&"counter_rotation"), {})


func test_use_for_both_leaves_the_axis_on_both() -> void:
	await _move(&"throttle_backward", 5, [0.0, 0.5])
	_menu.prompt.custom_action.emit(&"share")
	assert_eq(_sides(&"throttle_forward"), {5: -1.0})
	assert_eq(_sides(&"counter_rotation"), {5: -1.0})


func test_a_button_is_not_taken_for_an_axis_and_clear_takes_both_directions() -> void:
	_menu.active_menu._on_button_pressed(&"throttle_backward", 0)
	var window: Control = _menu.key_assignment_window
	window._start_listening()
	window.delay_timer.stop()
	var button := InputEventJoypadButton.new()
	button.pressed = true
	window._process_input_event(button)
	assert_null(window.last_input_event)
	window.clear_button.pressed.emit()
	assert_eq(_sides(&"throttle_backward"), {})
	assert_eq(_sides(&"throttle_forward"), {})
	assert_eq(_text(&"throttle_backward").strip_edges(), "")


func test_a_second_axis_goes_beside_the_first() -> void:
	await _move(&"throttle_backward", 6, [0.0, 0.5], 1)
	assert_eq(_sides(&"throttle_backward"), {int(LEVER): 1.0, 6: 1.0})
	assert_eq([_text(&"throttle_backward"), _text(&"throttle_backward", 1)], ["Axis 3", "Axis 7"])


func test_a_second_sticks_axis_leaves_the_first_stick_what_it_had() -> void:
	_menu.bindings.sticks = [0, 1] as Array[int]
	_menu.active_menu._on_button_pressed(&"throttle_backward", 1)
	_menu._event = _motion(LEVER, 1.0)
	_menu._event.device = 1
	_menu._action = &"throttle_backward"
	_menu._old = null
	_menu._add_axis()
	for action: StringName in [&"throttle_backward", &"throttle_forward"]:
		var devices := InputMap.action_get_events(action).map(func(e: InputEvent) -> int: return e.device)
		devices.sort()
		assert_eq(devices, [0, 1], action)


func test_a_gamepads_inputs_are_not_shown_as_the_sticks() -> void:
	var pads := _motion(JOY_AXIS_RIGHT_Y, -1.0)
	pads.device = 3
	InputMap.action_add_event(&"throttle_backward", pads)
	_menu.active_menu.gamepads = [3] as Array[int]
	_menu.refresh()
	assert_eq(_text(&"throttle_backward"), "Axis 3")
	assert_eq(_text(&"throttle_backward", 1).strip_edges(), "")


func test_direction_and_deadzone_are_set_in_the_list() -> void:
	var list: Control = _menu.active_menu
	list.device = 0
	list.joy_name = STICK
	_menu.refresh()
	var row: Dictionary = list._settings[&"throttle_backward"]
	assert_eq([row.direction.text, row.number.text], ["Normal", "5%"])
	row.direction.button_pressed = true
	row.slider.value = 0.12
	assert_eq([row.direction.text, row.number.text], ["Inverted", "12%"])
	assert_true(AxisTuning.tuning_of(STICK, LEVER).invert)
	assert_almost_eq(AxisTuning.tuning_of(STICK, LEVER).deadzone, 0.12, 0.0001)
	assert_false(AxisTuning.tuning_of(STICK, 0).invert, "yaw's is its own")
	assert_does_not_have(list._settings, &"fire_primary")


func test_an_entry_without_an_axis_has_nothing_to_set() -> void:
	InputMap.action_erase_events(&"throttle_backward")
	InputMap.action_erase_events(&"throttle_forward")
	_menu.active_menu.device = 0
	_menu.active_menu.joy_name = STICK
	_menu.refresh()
	assert_true(_menu.active_menu._settings[&"throttle_backward"].direction.disabled)
	assert_false(_menu.active_menu._settings[&"throttle_backward"].slider.editable)


func test_a_stick_the_game_does_not_know_by_name_still_shows_its_inputs() -> void:
	_menu.active_menu.gamepads = [0] as Array[int]
	_menu.active_menu.device = 0
	_menu.active_menu.joy_name = "Some Unknown Controller"
	_menu.refresh()
	assert_eq(_text(&"right_rotation"), "Axis 1")
	assert_false(_menu.active_menu._settings[&"right_rotation"].direction.disabled)
