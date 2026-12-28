extends GutTest
## Clearing a binding, and the question when an input is already in use (#95): Replace, Use
## for both or Cancel, on the keyboard page and the controller page alike, and that each
## outlives a restart.

const InputBindings := preload("res://ui/options/input_bindings.gd")
const Prompt := preload("res://ui/options/binding_conflict_prompt.gd")
const KEYBOARD_SCENE := "res://ui/options/scenes/menus/options_menu/input/input_options_menu.tscn"

const ACTION_A := &"zz_test_conflict_a"
const ACTION_B := &"zz_test_conflict_b"
const PAD_SLOT := {label = "", kind = &"button", index = JOY_BUTTON_MISC1}
const PAD := "Xbox Wireless Controller"
const STICK := "VKBsim Gladiator EVO R"

var bindings: ControllerBindings
var _config: ConfigFile


func before_each() -> void:
	bindings = ControllerBindings.new()
	bindings.persist = false
	PlayerConfig.load_config_file()
	_config = ConfigFile.new()
	_config.parse(PlayerConfig.config_file.encode_to_text())
	for action in [ACTION_A, ACTION_B]:
		InputMap.add_action(action)


## Puts back the player's own settings (tests/run.sh also keeps them apart).
func after_each() -> void:
	InputMap.load_from_project_settings()
	PlayerConfig.config_file = _config
	PlayerConfig._save_config_file()


func _key(code: Key, shift := false) -> InputEventKey:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.shift_pressed = shift
	return key


func _button(index: JoyButton, device := -1) -> InputEventJoypadButton:
	var button := InputEventJoypadButton.new()
	button.button_index = index
	button.device = device
	return button


func _axis(axis: JoyAxis, value: float, device := -1) -> InputEventJoypadMotion:
	var motion := InputEventJoypadMotion.new()
	motion.axis = axis
	motion.axis_value = value
	motion.device = device
	return motion


func _keys_of(action: StringName) -> Array[String]:
	var texts: Array[String] = []
	for event in InputMap.action_get_events(action):
		if event is InputEventKey:
			texts.append(InputHints.key_text(event))
	return texts


## The game started again: the project's bindings, then the saved ones, then the pads'.
func _restart(pads := {}) -> void:
	PlayerConfig.config_file = null
	InputMap.load_from_project_settings()
	AppSettings.set_inputs_from_config()
	ControllerDefaults.apply_for(pads)


# --- What counts as in use ---------------------------------------------------

func test_keys_are_the_same_by_what_is_printed_on_them() -> void:
	var typed := InputEventKey.new()
	typed.keycode = KEY_W
	assert_true(InputBindings.same_input(_key(KEY_W), typed), "saved by place or by letter")
	assert_false(InputBindings.same_input(_key(KEY_W), _key(KEY_W, true)), "Shift+W is another")
	assert_false(InputBindings.same_input(_key(KEY_W), _button(JOY_BUTTON_A)))


func test_each_direction_of_an_axis_is_its_own_input() -> void:
	assert_true(InputBindings.same_input(_axis(JOY_AXIS_LEFT_X, 0.6), _axis(JOY_AXIS_LEFT_X, 1.0)))
	assert_false(InputBindings.same_input(_axis(JOY_AXIS_LEFT_X, 0.6), _axis(JOY_AXIS_LEFT_X, -1.0)))


func test_two_devices_do_not_clash_unless_a_binding_is_for_any() -> void:
	assert_false(InputBindings.same_input(_button(JOY_BUTTON_A, 0), _button(JOY_BUTTON_A, 1)))
	assert_true(InputBindings.same_input(_button(JOY_BUTTON_A, 0), _button(JOY_BUTTON_A, -1)))


func test_only_actions_of_the_same_mode_clash() -> void:
	assert_true(bindings.clashes(_key(KEY_W), &"rts_camera_left").has(&"rts_camera_forward"))
	assert_false(bindings.clashes(_key(KEY_W), &"rts_camera_left").has(&"rotate_down_full"))
	assert_eq(bindings.clashes(_key(KEY_W), &"comms"), [&"rotate_down_full"] as Array[StringName])
	assert_eq(bindings.clashes(_key(KEY_F4), &"rts_camera_left"), [&"rts_mode_toggle"] as Array[StringName],
			"a switch between modes works in both")


# --- The keyboard page -------------------------------------------------------

## The page, with no pad's page beside it.
func _keyboard_menu() -> Control:
	var menu: Control = load(KEYBOARD_SCENE).instantiate()
	var list: InputActionsDeviceTable = menu.get_node("%InputActionsDeviceTable")
	list.action_group_input_devices = [1, 1] as Array[int]
	list.input_icon_mapper = null  # Asks the display server for key names: headless has none.
	add_child_autofree(menu)
	await wait_process_frames(2)
	return menu


## Presses the entry of [param action] in [param column], then [param event].
func _choose_key(menu: Control, action: StringName, column: int, event: InputEvent) -> void:
	menu.active_menu._on_button_pressed(action, column)
	menu.key_assignment_window.last_input_event = event
	menu.key_assignment_window.confirm()
	await wait_process_frames(2)


func _entry(menu: Control, action: StringName, column := 0) -> Button:
	return menu.active_menu._get_button_by_action(action, column)


func test_a_free_key_asks_nothing() -> void:
	var menu := await _keyboard_menu()
	await _choose_key(menu, &"comms", 0, _key(KEY_J))
	assert_false(menu.prompt.visible)
	assert_eq(_keys_of(&"comms"), ["J"])
	assert_eq(_entry(menu, &"comms").text, "J")


func test_a_key_in_use_asks_and_replace_takes_it() -> void:
	var menu := await _keyboard_menu()
	await _choose_key(menu, &"comms", 0, _key(KEY_T))
	assert_true(menu.prompt.visible)
	assert_string_contains(menu.prompt.dialog_text, "Target Next")
	assert_eq(_keys_of(&"comms"), ["C"], "nothing changes before the answer")
	menu.prompt.confirmed.emit()
	assert_eq(_keys_of(&"comms"), ["T"])
	assert_eq(_keys_of(&"target_next"), [])
	assert_eq(_entry(menu, &"target_next").text.strip_edges(), "", "the list shows it")
	_restart()
	assert_eq(_keys_of(&"comms"), ["T"], "after a restart")
	assert_eq(_keys_of(&"target_next"), [], "still without a key after a restart")


func test_use_for_both_leaves_a_key_on_both() -> void:
	var menu := await _keyboard_menu()
	await _choose_key(menu, &"comms", 0, _key(KEY_T))
	menu.prompt.custom_action.emit(&"share")
	for when in ["now", "after a restart"]:
		assert_eq(_keys_of(&"comms"), ["T"], when)
		assert_eq(_keys_of(&"target_next"), ["T"], when)
		_restart()


func test_cancel_leaves_both_keys_alone() -> void:
	var menu := await _keyboard_menu()
	await _choose_key(menu, &"comms", 0, _key(KEY_T))
	menu.prompt.canceled.emit()
	for when in ["now", "after a restart"]:
		assert_eq(_keys_of(&"comms"), ["C"], when)
		assert_eq(_keys_of(&"target_next"), ["T"], when)
		_restart()


func test_clear_takes_an_actions_last_key_and_it_stays_listed() -> void:
	var menu := await _keyboard_menu()
	menu.active_menu._on_button_pressed(&"comms", 0)
	await wait_process_frames(1)
	assert_false(menu.key_assignment_window.clear_button.disabled)
	menu.key_assignment_window.clear_button.pressed.emit()
	assert_eq(_keys_of(&"comms"), [])
	_restart()
	assert_eq(_keys_of(&"comms"), [], "after a restart")
	var again := await _keyboard_menu()
	assert_not_null(_entry(again, &"comms"), "still there to bind")
	assert_eq(_keys_of(&"comms"), [], "opening the page brings nothing back")
	await _choose_key(again, &"comms", 0, _key(KEY_J))
	_restart()
	assert_eq(_keys_of(&"comms"), ["J"], "bound again")


func test_clear_takes_only_the_chosen_key() -> void:
	var menu := await _keyboard_menu()
	await _choose_key(menu, &"comms", 1, _key(KEY_J))
	assert_eq(_keys_of(&"comms"), ["C", "J"])
	menu.active_menu._on_button_pressed(&"comms", 0)
	menu.key_assignment_window.clear_button.pressed.emit()
	assert_eq(_keys_of(&"comms"), ["J"])


func test_an_empty_entry_has_nothing_to_clear() -> void:
	var menu := await _keyboard_menu()
	menu.active_menu._on_button_pressed(&"comms", 1)
	assert_true(menu.key_assignment_window.clear_button.disabled)


func test_listening_ends_so_the_buttons_can_be_reached() -> void:
	var menu := await _keyboard_menu()
	menu.active_menu._on_button_pressed(&"comms", 0)
	var window: Control = menu.key_assignment_window
	await wait_process_frames(5)
	assert_true(window.listening)
	await wait_seconds(window.LISTEN_TIME + 0.5)
	assert_false(window.listening)
	assert_eq(window.get_viewport().gui_get_focus_owner(), window.listen_button)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		for button: Button in [window.listen_button, window.clear_button, window.close_button]:
			assert_ne(button.find_valid_focus_neighbor(side), window.input_text_edit, "moving about doesn't listen again")


func test_reset_brings_cleared_actions_back() -> void:
	var menu := await _keyboard_menu()
	menu.active_menu._on_button_pressed(&"comms", 0)
	menu.key_assignment_window.clear_button.pressed.emit()
	menu.reset_inputs()
	assert_eq(_keys_of(&"comms"), ["C"])
	assert_eq(_entry(menu, &"comms").text, "C")
	_restart()
	assert_eq(_keys_of(&"comms"), ["C"], "after a restart")


func test_opening_the_page_keeps_saved_keys_beside_a_gamepads_default() -> void:
	ControllerDefaults.apply_for({0: PAD})
	bindings.persist = true
	bindings.assign(_key(KEY_J), &"target_next")
	_restart({0: PAD})
	await _keyboard_menu()
	assert_eq(_keys_of(&"target_next"), ["T", "J"])
	assert_true(bindings.has_input(_button(JOY_BUTTON_RIGHT_SHOULDER, 0), &"target_next"))


# --- The help panel ----------------------------------------------------------

func test_the_help_names_changed_shared_and_cleared_keys() -> void:
	bindings.assign(_key(KEY_J), &"comms", InputMap.action_get_events(&"comms")[0])
	bindings.assign(_key(KEY_J), &"target_next", null, false)
	assert_eq(Array(InputHints.texts([&"comms"], InputHints.KEYBOARD)), ["J"])
	assert_eq(Array(InputHints.texts([&"target_next", &"comms"], InputHints.KEYBOARD)), ["T", "J"])
	bindings.clear(InputMap.action_get_events(&"comms")[0], &"comms")
	assert_eq(Array(InputHints.texts([&"comms"], InputHints.KEYBOARD)), [])


# --- The controller page's rules ---------------------------------------------

func test_a_pad_input_shared_with_a_default_outlives_a_restart() -> void:
	bindings.persist = true
	ControllerDefaults.apply_for({0: PAD})
	bindings.bind({kind = &"button", index = JOY_BUTTON_A}, &"comms", false)
	_restart({0: PAD})
	assert_true(bindings.has_input(_button(JOY_BUTTON_A, 0), &"fire_primary"))
	assert_true(bindings.has_input(_button(JOY_BUTTON_A, 0), &"comms"))


func test_a_pad_input_replaced_or_cleared_outlives_a_restart() -> void:
	bindings.persist = true
	ControllerDefaults.apply_for({0: PAD})
	bindings.bind({kind = &"button", index = JOY_BUTTON_A}, &"comms")
	bindings.bind({kind = &"button", index = JOY_BUTTON_Y}, &"")
	_restart({0: PAD})
	assert_false(bindings.has_input(_button(JOY_BUTTON_A, 0), &"fire_primary"))
	assert_true(bindings.has_input(_button(JOY_BUTTON_A, 0), &"comms"))
	assert_true(InputMap.action_get_events(&"radial_menu").is_empty(), "its only input")


func test_a_sticks_button_does_not_take_a_gamepads_default() -> void:
	bindings.persist = true
	ControllerDefaults.apply_for({0: PAD, 1: STICK})
	bindings.assign(_button(JOY_BUTTON_X, 1), &"comms")
	_restart({0: PAD, 1: STICK})
	assert_true(bindings.has_input(_button(JOY_BUTTON_X, 0), &"fire_secondary"))
	assert_true(bindings.has_input(_button(JOY_BUTTON_X, 1), &"comms"))


# --- The prompt --------------------------------------------------------------

func test_the_prompt_reports_replace_share_or_cancel() -> void:
	var prompt := Prompt.new()
	add_child_autofree(prompt)
	var answers: Array = []
	prompt.answered.connect(func(choice: int) -> void: answers.append(choice))
	prompt.ask("F13", [ACTION_A], "B")
	assert_true(prompt.visible)
	prompt.confirmed.emit()
	prompt.ask("F13", [ACTION_A], "B")
	prompt.custom_action.emit(&"share")
	prompt.ask("F13", [ACTION_A], "B")
	prompt.canceled.emit()
	assert_eq(answers, [Prompt.Choice.REPLACE, Prompt.Choice.SHARE,
			Prompt.Choice.CANCEL])


# --- Controller page: the prompt, Clear, and no silent taking ----------------

func _controller_menu() -> DeviceBindingsMenu:
	var menu := DeviceBindingsMenu.new()
	menu.keyboard_scene_path = ""
	menu.bindings.persist = false
	add_child_autofree(menu)
	return menu


## Opens the page's editor for PAD_SLOT and picks `action` in it, as the player would.
func _choose_on_pad(menu: DeviceBindingsMenu, action: StringName) -> void:
	menu._open_editor({name = "Test", slots = [PAD_SLOT]})
	for i in menu._action_picker.item_count:
		if menu._action_picker.get_item_metadata(i) == action:
			menu._action_picker.select(i)


func test_a_pad_input_in_use_asks_before_it_is_taken() -> void:
	var menu := _controller_menu()
	await wait_process_frames(2)
	menu.bindings.bind(PAD_SLOT, ACTION_A)
	_choose_on_pad(menu, ACTION_B)
	menu._edit_dialog.get_ok_button().pressed.emit()
	assert_true(menu.prompt.visible, "the prompt shows")
	assert_eq(menu.bindings.actions_on(PAD_SLOT), [ACTION_A] as Array[StringName], "not taken yet")


func test_pad_replace_moves_the_input() -> void:
	var menu := _controller_menu()
	await wait_process_frames(2)
	menu.bindings.bind(PAD_SLOT, ACTION_A)
	_choose_on_pad(menu, ACTION_B)
	menu._edit_dialog.get_ok_button().pressed.emit()
	menu.prompt.confirmed.emit()
	assert_eq(menu.bindings.actions_on(PAD_SLOT), [ACTION_B] as Array[StringName])


func test_pad_use_for_both_keeps_it_on_both() -> void:
	var menu := _controller_menu()
	await wait_process_frames(2)
	menu.bindings.bind(PAD_SLOT, ACTION_A)
	_choose_on_pad(menu, ACTION_B)
	menu._edit_dialog.get_ok_button().pressed.emit()
	menu.prompt.custom_action.emit(&"share")
	assert_eq(menu.bindings.actions_on(PAD_SLOT), [ACTION_A, ACTION_B] as Array[StringName])


func test_pad_cancel_changes_nothing() -> void:
	var menu := _controller_menu()
	await wait_process_frames(2)
	menu.bindings.bind(PAD_SLOT, ACTION_A)
	_choose_on_pad(menu, ACTION_B)
	menu._edit_dialog.get_ok_button().pressed.emit()
	menu.prompt.canceled.emit()
	assert_eq(menu.bindings.actions_on(PAD_SLOT), [ACTION_A] as Array[StringName])


func test_a_free_pad_input_asks_nothing() -> void:
	var menu := _controller_menu()
	await wait_process_frames(2)
	_choose_on_pad(menu, ACTION_B)
	menu._edit_dialog.get_ok_button().pressed.emit()
	assert_false(menu.prompt.visible)
	assert_eq(menu.bindings.actions_on(PAD_SLOT), [ACTION_B] as Array[StringName])


func test_clear_unbinds_a_pad_input_on_the_controller_page() -> void:
	var menu := _controller_menu()
	await wait_process_frames(2)
	menu.bindings.bind(PAD_SLOT, ACTION_A)
	_choose_on_pad(menu, ACTION_A)
	menu._edit_dialog.custom_action.emit(&"clear")
	assert_true(menu.bindings.actions_on(PAD_SLOT).is_empty())


func test_the_prompt_opens_on_cancel_and_ignores_the_press_that_opened_it() -> void:
	var prompt := Prompt.new()
	add_child_autofree(prompt)
	prompt.ask("F13", [ACTION_A], "B", _key(KEY_F13))
	await wait_process_frames(2)
	assert_eq(prompt.gui_get_focus_owner(), prompt.get_cancel_button())
	assert_true(prompt.ignores(_key(KEY_ENTER)), "just opened")
	assert_false(prompt.ignores(InputEventMouseButton.new()), "a mouse has to aim")
	await wait_seconds(Prompt.GRACE + 0.1)
	assert_false(prompt.ignores(_key(KEY_ENTER)))
	prompt._held = true
	assert_true(prompt.ignores(_key(KEY_F13)), "still held down")
	assert_false(prompt.ignores(_key(KEY_ENTER)))


func test_setting_a_shared_input_to_what_it_does_asks_nothing() -> void:
	var menu := _controller_menu()
	await wait_process_frames(2)
	menu.bindings.bind(PAD_SLOT, ACTION_A)
	menu.bindings.bind(PAD_SLOT, ACTION_B, false)
	_choose_on_pad(menu, ACTION_B)
	menu._edit_dialog.get_ok_button().pressed.emit()
	assert_false(menu.prompt.visible)
	assert_eq(menu.bindings.actions_on(PAD_SLOT), [ACTION_A, ACTION_B] as Array[StringName])


func test_the_pad_label_keeps_the_focus_through_the_dialogs() -> void:
	var menu := _controller_menu()
	await wait_process_frames(2)
	menu._step(1)
	menu._on_layout_picked(0)
	menu.bindings.bind(PAD_SLOT, ACTION_A)
	for answer: Signal in [menu.prompt.confirmed, menu.prompt.canceled]:
		menu._diagram._buttons[3].grab_focus()
		_choose_on_pad(menu, ACTION_B if answer == menu.prompt.confirmed else ACTION_A)
		await wait_process_frames(2)
		menu._edit_dialog.get_ok_button().pressed.emit()
		await wait_process_frames(2)
		assert_true(menu.prompt.visible)
		menu.prompt.hide()
		answer.emit()
		await wait_process_frames(2)
		assert_eq(get_viewport().gui_get_focus_owner(), menu._diagram._buttons[3])


## A key pressed and let go in the open prompt.
func _press_in(prompt: Window, code: Key) -> void:
	for down in [true, false]:
		var event := _key(code)
		event.keycode = code
		event.pressed = down
		prompt.push_input(event)


func test_a_press_only_answers_the_prompt_after_a_moment() -> void:
	var prompt := Prompt.new()
	add_child_autofree(prompt)
	watch_signals(prompt)
	prompt.ask("F13", [ACTION_A], "B")
	await wait_process_frames(2)
	_press_in(prompt, KEY_ENTER)
	assert_signal_not_emitted(prompt, "answered")
	await wait_seconds(Prompt.GRACE + 0.1)
	_press_in(prompt, KEY_ENTER)
	assert_signal_emitted_with_parameters(prompt, "answered", [Prompt.Choice.CANCEL])


func test_the_press_that_opened_the_prompt_counts_until_let_go() -> void:
	var event := _key(KEY_ENTER)
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	var prompt := Prompt.new()
	add_child_autofree(prompt)
	prompt.ask("Enter", [ACTION_A], "B", event)
	await wait_seconds(Prompt.GRACE + 0.1)
	assert_true(prompt.ignores(event), "still held")
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await wait_process_frames(2)
	assert_false(prompt.ignores(event), "let go")


func test_a_gamepad_can_get_a_button_the_action_has_on_a_stick() -> void:
	bindings.sticks = [1]
	bindings.assign(_button(JOY_BUTTON_MISC1, 1), ACTION_A)
	bindings.bind(PAD_SLOT, ACTION_A)
	var events := InputMap.action_get_events(ACTION_A)
	assert_eq(events.size(), 1, "one for every controller, in place of the stick's")
	assert_eq(events[0].device, -1)
