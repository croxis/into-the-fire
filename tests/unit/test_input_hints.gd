extends GutTest
## The player's bindings in words, for the device in use (InputHints, #99).

const TURN := [&"hint_a", &"hint_b"]


func before_each() -> void:
	for action: StringName in TURN:
		InputMap.add_action(action)


func after_each() -> void:
	for action: StringName in TURN:
		InputMap.erase_action(action)


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e


func _button(index: JoyButton, device := -1) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = index
	e.device = device
	return e


func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	e.device = -1
	return e


func _texts(device: int, layout := ControllerLayouts.XBOX) -> Array:
	return Array(InputHints.texts(TURN, device, layout))


func test_keys_are_named_as_printed_on_them() -> void:
	for pair: Array in [[KEY_W, "W"], [KEY_BRACKETRIGHT, "]"], [KEY_SHIFT, "Shift"], [KEY_SPACE, "Space"], [KEY_LEFT, "Left arrow"]]:
		assert_eq(InputHints.key_text(_key(pair[0])), pair[1])
	var alt_space := _key(KEY_SPACE)
	alt_space.alt_pressed = true
	assert_eq(InputHints.key_text(alt_space), "Alt+Space")


func test_each_device_gets_its_own_binding() -> void:
	InputMap.action_add_event(TURN[0], _key(KEY_T))
	InputMap.action_add_event(TURN[0], _button(JOY_BUTTON_RIGHT_SHOULDER))
	assert_eq(_texts(InputHints.KEYBOARD), ["T"])
	assert_eq(_texts(0), ["RB"])
	assert_eq(_texts(0, ControllerLayouts.PLAYSTATION), ["R1"], "named as on the pad in hand")


func test_a_rebind_shows_at_once() -> void:
	InputMap.action_add_event(TURN[0], _key(KEY_T))
	InputMap.action_erase_events(TURN[0])
	InputMap.action_add_event(TURN[0], _key(KEY_G))
	assert_eq(_texts(InputHints.KEYBOARD), ["G"])


func test_one_sticks_directions_are_said_as_the_stick() -> void:
	InputMap.action_add_event(TURN[0], _axis(JOY_AXIS_LEFT_X, -1.0))
	assert_eq(_texts(0), ["Left stick left"], "alone: which way")
	InputMap.action_add_event(TURN[1], _axis(JOY_AXIS_LEFT_Y, 1.0))
	assert_eq(_texts(0), ["Left stick"])


func test_a_flight_sticks_own_axes_are_said_as_the_stick() -> void:
	InputMap.action_add_event(TURN[0], _axis(JOY_AXIS_LEFT_X, -1.0))
	InputMap.action_add_event(TURN[1], _axis(JOY_AXIS_LEFT_Y, 1.0))
	assert_eq(_texts(0, ControllerLayouts.STICK), ["Stick"])


func test_a_binding_for_another_pad_or_none_is_left_out() -> void:
	InputMap.action_add_event(TURN[0], _button(JOY_BUTTON_A, 0))
	assert_eq(_texts(0), ["A"])
	assert_eq(_texts(1), [], "pad 1's A does nothing")
	assert_eq(_texts(InputHints.KEYBOARD), [])


func test_the_device_follows_real_use_only() -> void:
	assert_eq(InputHints.device_of(_key(KEY_W), 0), InputHints.KEYBOARD)
	assert_eq(InputHints.device_of(_button(JOY_BUTTON_A, 2), InputHints.KEYBOARD), 2)
	assert_eq(InputHints.device_of(InputEventMouseMotion.new(), 0), 0, "a nudged mouse")
	var drift := _axis(JOY_AXIS_LEFT_X, 0.1)
	drift.device = 0
	assert_eq(InputHints.device_of(drift, InputHints.KEYBOARD), InputHints.KEYBOARD, "a drifting stick")


func test_every_game_binding_has_words() -> void:
	for action in [&"forward_full_thrust", &"autobreak_toggle", &"target_next", &"comms", &"fire_primary", &"target_subsystem"]:
		assert_eq(InputHints.texts([action], InputHints.KEYBOARD).size(), 1, action)
