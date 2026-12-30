extends GutTest
## What a controller axis gives for how far it is pushed: deadzone, curve, full travel,
## invert and zero point, per flight stick; and the names of a flight stick's inputs.

const AxisTuning := preload("res://ui/options/axis_tuning.gd")
const AxisPanel := preload("res://ui/options/axis_panel.gd")
const STICK := "VKBsim Gladiator EVO R"
const PAD := "Xbox Wireless Controller"
const LESS := &"zz_test_axis_less"
const MORE := &"zz_test_axis_more"

var _config: ConfigFile


func before_each() -> void:
	PlayerConfig.load_config_file()
	_config = ConfigFile.new()
	_config.parse(PlayerConfig.config_file.encode_to_text())
	PlayerConfig.erase_section_key(AxisTuning.SECTION, AxisTuning.KEY)
	for action in [LESS, MORE]:
		InputMap.add_action(action, 0.5)


func after_each() -> void:
	for action in [LESS, MORE]:
		InputMap.erase_action(action)
	PlayerConfig.config_file = _config
	PlayerConfig._save_config_file()


func _with(changes: Dictionary) -> Dictionary:
	var tuning := AxisTuning.DEFAULTS.duplicate()
	tuning.merge(changes, true)
	return tuning


func test_a_flight_stick_answers_from_the_first_few_percent_and_evenly() -> void:
	var tuning := AxisTuning.tuning_of(STICK, JOY_AXIS_LEFT_X)
	assert_eq(AxisTuning.shape(0.02, tuning), 0.0)
	assert_almost_eq(AxisTuning.shape(0.1, tuning), 0.07, 0.01)
	assert_almost_eq(AxisTuning.shape(0.5, tuning), 0.485, 0.01)
	assert_almost_eq(AxisTuning.shape(-0.5, tuning), -0.485, 0.01)
	assert_eq(AxisTuning.shape(1.0, tuning), 1.0)
	assert_eq(AxisTuning.shape(-1.0, tuning), -1.0)


func test_a_thumbstick_has_a_wider_deadzone_and_is_gentle_near_it() -> void:
	var tuning := AxisTuning.tuning_of(PAD, JOY_AXIS_LEFT_X)
	assert_eq(AxisTuning.shape(0.14, tuning), 0.0)
	assert_between(AxisTuning.shape(0.4, tuning), 0.05, 0.25)
	assert_eq(AxisTuning.shape(1.0, tuning), 1.0)


func test_invert_curve_and_full_at() -> void:
	assert_almost_eq(AxisTuning.shape(0.5, _with({"deadzone": 0.0, "invert": true})), -0.5, 0.001)
	assert_almost_eq(AxisTuning.shape(-0.5, _with({"deadzone": 0.0, "curve": 2.0})), -0.25, 0.001)
	assert_eq(AxisTuning.shape(0.8, _with({"full_at": 0.8})), 1.0)


func test_a_lever_can_have_its_zero_at_either_end() -> void:
	var low := _with({"deadzone": 0.0, "zero": AxisTuning.Zero.LOW})
	assert_eq(AxisTuning.shape(-1.0, low), 0.0)
	assert_almost_eq(AxisTuning.shape(0.5, low), 0.75, 0.001)
	assert_eq(AxisTuning.shape(1.0, low), 1.0)
	var high := _with({"deadzone": 0.0, "zero": AxisTuning.Zero.HIGH})
	assert_eq(AxisTuning.shape(1.0, high), 0.0)
	assert_eq(AxisTuning.shape(-1.0, high), -1.0)
	assert_eq(AxisTuning.shape(0.0, low), 0.0, "not moved since the start: not known to be at half")


func test_settings_are_kept_per_stick_and_axis() -> void:
	AxisTuning.set_tuning(STICK, 2, "invert", true)
	assert_true(AxisTuning.tuning_of(STICK, 2).invert)
	assert_eq(AxisTuning.tuning_of(STICK, 2).deadzone, AxisTuning.OTHER_AXIS_DEADZONE, "the rest stays default")
	assert_false(AxisTuning.tuning_of(STICK, 1).invert)
	assert_false(AxisTuning.tuning_of("T.16000M Joystick", 2).invert)
	var kept := ConfigFile.new()
	assert_eq(kept.load(PlayerConfig.CONFIG_FILE_LOCATION), OK)
	assert_true(kept.get_value(AxisTuning.SECTION, AxisTuning.KEY)[STICK][2].invert, "in the file")
	AxisTuning.reset(STICK)
	assert_false(AxisTuning.tuning_of(STICK, 2).invert)


## The first device number no test or machine has a stick on; without a name it is a gamepad.
func _push(value: float) -> void:
	var motion := InputEventJoypadMotion.new()
	motion.device = 7
	motion.axis = JOY_AXIS_LEFT_Y
	motion.axis_value = value
	Input.parse_input_event(motion)
	Input.flush_buffered_events()


func test_an_axis_drives_its_two_actions() -> void:
	for side: Array in [[LESS, -1.0], [MORE, 1.0]]:
		var motion := InputEventJoypadMotion.new()
		motion.device = 7
		motion.axis = JOY_AXIS_LEFT_Y
		motion.axis_value = side[1]
		InputMap.action_add_event(side[0], motion)
	_push(0.4)
	assert_between(AxisTuning.axis(LESS, MORE), 0.05, 0.25, "well under the action's own deadzone of 0.5")
	_push(1.0)
	assert_eq(AxisTuning.axis(LESS, MORE), 1.0)
	AxisTuning.set_tuning("", JOY_AXIS_LEFT_Y, "invert", true)
	assert_eq(AxisTuning.axis(LESS, MORE), -1.0)
	AxisTuning.reset("")
	_push(-1.0)
	assert_eq(AxisTuning.axis(LESS, MORE), -1.0)
	_push(0.0)
	assert_eq(AxisTuning.axis(LESS, MORE), 0.0)


func test_a_key_on_a_flight_axis_gives_full() -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F13
	InputMap.action_add_event(MORE, key)
	assert_eq(AxisTuning.axis(LESS, MORE), 0.0)
	_press_key(true)
	assert_eq(AxisTuning.axis(LESS, MORE), 1.0)
	assert_eq(AxisTuning.axis(MORE, LESS), -1.0)
	_press_key(false)
	assert_eq(AxisTuning.axis(LESS, MORE), 0.0)


func _press_key(pressed: bool) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F13
	key.pressed = pressed
	Input.parse_input_event(key)
	Input.flush_buffered_events()


func test_a_flight_sticks_inputs_are_numbered() -> void:
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_A
	assert_eq(InputHints.numbered_text(button), "Button 1")
	button.button_index = 40 as JoyButton
	assert_eq(InputHints.numbered_text(button), "Button 41")
	button.button_index = JOY_BUTTON_DPAD_UP
	assert_eq(InputHints.numbered_text(button), "Hat up / Button 12", "Godot can't tell them apart")
	var motion := InputEventJoypadMotion.new()
	motion.axis = JOY_AXIS_RIGHT_X
	motion.axis_value = -1.0
	assert_eq(InputHints.numbered_text(motion), "Axis 3 -")
	motion.axis_value = 1.0
	assert_eq(InputHints.numbered_text(motion), "Axis 3 +")


func test_a_gamepads_unlisted_button_is_not_numbered() -> void:
	var button := InputEventJoypadButton.new()
	button.device = -1
	button.button_index = JOY_BUTTON_MISC1
	InputMap.action_add_event(MORE, button)
	assert_eq(Array(InputHints.texts([MORE], 0)), ["Misc"])
	assert_eq(Array(InputHints.texts([MORE], 0, ControllerLayouts.STICK)), ["Button 16"])


func test_a_gamepads_axes_can_be_set_too() -> void:
	AxisTuning.set_tuning(PAD, JOY_AXIS_RIGHT_X, "deadzone", 0.3)
	assert_eq(AxisTuning.tuning_of(PAD, JOY_AXIS_RIGHT_X).deadzone, 0.3)
	assert_eq(AxisTuning.tuning_of(PAD, JOY_AXIS_RIGHT_Y).deadzone, 0.15)
	var panel := AxisPanel.new()
	add_child_autofree(panel)
	panel.show_device(0, PAD)
	assert_true((panel.find_child("Invert4", true, false) as Button).disabled, "a trigger has one direction")
	assert_false((panel.find_child("Invert1", true, false) as Button).disabled)


func test_every_controller_plugged_in_has_the_axis_settings() -> void:
	var menu := DeviceBindingsMenu.new()
	menu.keyboard_scene_path = ""  # A headless run can't name keys.
	add_child_autofree(menu)
	for joy_name: String in [STICK, PAD]:
		menu._pages.assign([{kind = &"gamepad", title = joy_name, key = joy_name, device = 7, layout = ControllerLayouts.XBOX}])
		menu._page = 0
		menu._tabs.current_tab = 1
		menu._show_page()
		assert_true(menu._axis_panel.visible)
		assert_false(menu._diagram.visible)
		menu._tabs.current_tab = 0
		assert_false(menu._axis_panel.visible)
		assert_true(menu._diagram.visible)


func test_the_panel_changes_the_sticks_settings() -> void:
	var panel := AxisPanel.new()
	add_child_autofree(panel)
	panel.show_device(0, STICK)
	var invert: Button = panel.find_child("Invert2", true, false)
	var deadzone: Slider = panel.find_child("deadzone2", true, false)
	assert_almost_eq(deadzone.value, AxisTuning.OTHER_AXIS_DEADZONE, 0.0001)
	invert.button_pressed = true
	deadzone.value = 0.1
	assert_true(AxisTuning.tuning_of(STICK, 2).invert)
	assert_almost_eq(AxisTuning.tuning_of(STICK, 2).deadzone, 0.1, 0.0001)
	panel.reset_axes()
	assert_false(invert.button_pressed)
	assert_almost_eq(deadzone.value, AxisTuning.OTHER_AXIS_DEADZONE, 0.0001)
