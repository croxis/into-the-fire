extends GutTest
## What gamepads do before the player binds anything (#99): each gamepad gets its own
## set, a flight stick keeps the project's, and the player's own bindings win.

const PAD := "Xbox Wireless Controller"
const STICK := "VKBsim Gladiator EVO R"


func after_each() -> void:
	InputMap.load_from_project_settings()


## The pad inputs [param device] can use for [param action]: ["axis 3 -1"].
func _on(action: StringName, device: int) -> Array:
	var out := []
	for event in InputMap.action_get_events(action):
		if event.device != -1 and event.device != device:
			continue
		if event is InputEventJoypadButton:
			out.append("button %d" % event.button_index)
		elif event is InputEventJoypadMotion:
			out.append("axis %d %d" % [event.axis, event.axis_value])
	return out


func test_a_gamepad_thrusts_with_the_right_stick_up_and_down() -> void:
	ControllerDefaults.apply({0: PAD}, [])
	assert_eq(_on(&"throttle_backward", 0), ["axis 3 -1"], "forward (the names are reversed)")
	assert_eq(_on(&"throttle_forward", 0), ["axis 3 1"], "back")


func test_a_gamepad_has_buttons_for_targets_and_the_radial_menu() -> void:
	ControllerDefaults.apply({0: PAD}, [])
	assert_eq(_on(&"target_next", 0), ["button %d" % JOY_BUTTON_RIGHT_SHOULDER])
	assert_eq(_on(&"target_prev", 0), ["button %d" % JOY_BUTTON_LEFT_SHOULDER])
	assert_eq(_on(&"radial_menu", 0), ["button %d" % JOY_BUTTON_Y])
	assert_eq(_on(&"trade", 0), ["button %d" % JOY_BUTTON_B])


func test_a_gamepad_rolls_both_ways_with_the_triggers() -> void:
	# A trigger only goes one way, so the stick's twist (one axis) rolled a pad right only.
	ControllerDefaults.apply({0: PAD}, [])
	assert_eq(_on(&"clock_rotation", 0), ["axis 5 1"])
	assert_eq(_on(&"counter_rotation", 0), ["axis 4 1"])


func test_a_flight_stick_keeps_the_projects_bindings() -> void:
	var before := {}
	for action: StringName in ControllerDefaults.GAMEPAD:
		before[action] = _on(action, 0)
	ControllerDefaults.apply({0: STICK}, [])
	for action: StringName in ControllerDefaults.GAMEPAD:
		assert_eq(_on(action, 0), before[action], action)


func test_a_stick_and_a_gamepad_each_have_their_own() -> void:
	ControllerDefaults.apply({0: STICK, 1: PAD}, [])
	assert_eq(_on(&"throttle_forward", 0), ["axis 2 -1"])
	assert_eq(_on(&"throttle_forward", 1), ["axis 3 1"])
	assert_eq(_on(&"left_rotation", 1), ["axis 0 -1"], "the second device steers too")
	assert_eq(_on(&"fire_primary", 1), ["button 0"])
	assert_eq(_on(&"radial_menu", 0), [], "a stick's buttons differ by maker")


func test_bindings_the_player_saved_are_left_alone() -> void:
	ControllerDefaults.apply({0: PAD}, [&"throttle_forward"])
	assert_eq(_on(&"throttle_forward", 0), ["axis 2 -1"])
	assert_eq(_on(&"throttle_backward", 0), ["axis 3 -1"])


func test_plugging_pads_in_and_out_leaves_nothing_behind() -> void:
	ControllerDefaults.apply({0: STICK, 1: PAD}, [])
	ControllerDefaults.apply({0: PAD}, [])
	ControllerDefaults.apply({0: PAD}, [])
	assert_eq(_on(&"throttle_forward", 0), ["axis 3 1"])
	assert_eq(_on(&"throttle_forward", 1), [])


func test_with_no_pad_the_options_show_a_gamepads() -> void:
	ControllerDefaults.apply({}, [])
	assert_eq(_on(&"throttle_forward", 0), ["axis 3 1"], "for any pad")


func test_the_keyboard_is_untouched() -> void:
	ControllerDefaults.apply({0: PAD}, [])
	assert_eq(InputHints.texts([&"target_next", &"fire_primary"], InputHints.KEYBOARD), PackedStringArray(["T", "Space"]))


func test_a_stick_keeps_its_own_when_a_gamepad_took_its_place() -> void:
	ControllerDefaults.apply({0: PAD, 1: STICK}, [])
	assert_eq(_on(&"left_rotation", 1), ["axis 0 -1"])
	assert_eq(_on(&"throttle_backward", 1), ["axis 2 1"])
	assert_eq(_on(&"throttle_backward", 0), ["axis 3 -1"])


func test_a_rebound_key_does_not_tie_the_action_to_one_pad() -> void:
	# Rebinding saves all of an action's inputs, the gamepad's with its device ID.
	ControllerDefaults.apply({0: PAD}, [])
	ControllerDefaults.apply({1: PAD}, [&"left_rotation"])
	assert_eq(_on(&"left_rotation", 1), ["axis 0 -1"])
	assert_eq(_on(&"left_rotation", 0), [])


func test_an_input_the_player_took_off_an_action_stays_off() -> void:
	ControllerDefaults.apply({0: PAD}, [])
	for event in InputMap.action_get_events(&"target_next"):
		if event is InputEventJoypadButton:
			InputMap.action_erase_event(&"target_next", event)
	ControllerDefaults.apply({0: PAD}, [&"target_next"])
	assert_eq(_on(&"target_next", 0), [])


func test_a_button_the_player_gave_something_else_gets_no_default() -> void:
	InputMap.action_add_event(&"comms", ControllerBindings.make_event({"kind": &"button", "index": JOY_BUTTON_Y}))
	ControllerDefaults.apply({0: PAD}, [&"comms"])
	assert_eq(_on(&"comms", 0), ["button %d" % JOY_BUTTON_Y])
	assert_eq(_on(&"radial_menu", 0), [])
