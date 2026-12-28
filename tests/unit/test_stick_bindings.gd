extends GutTest
## A flight stick's saved bindings follow the stick, not the device number it had that day:
## Godot hands out the lowest free number, so plugging order decides it.

const PAD := "Xbox Wireless Controller"
const STICK := "VKBsim Gladiator EVO R"
const LEFT_STICK := "VKBsim Gladiator EVO L"

var bindings: ControllerBindings
var _config: ConfigFile


## Starts from no saved bindings.
func before_each() -> void:
	bindings = ControllerBindings.new()
	PlayerConfig.load_config_file()
	_config = PlayerConfig.config_file
	PlayerConfig.config_file = ConfigFile.new()
	PlayerConfig._save_config_file()


## Puts back the player's own settings (tests/run.sh also keeps them apart).
func after_each() -> void:
	InputMap.load_from_project_settings()
	PlayerConfig.config_file = _config
	PlayerConfig._save_config_file()


func _key(code: Key) -> InputEventKey:
	var key := InputEventKey.new()
	key.physical_keycode = code
	return key


func _button(index: JoyButton, device: int) -> InputEventJoypadButton:
	var button := InputEventJoypadButton.new()
	button.button_index = index
	button.device = device
	return button


## Whether pressing [param index] on [param device] does [param action], as the game asks it.
func _does(device: int, index: JoyButton, action: StringName) -> bool:
	var press := _button(index, device)
	press.pressed = true
	return InputMap.event_is_action(press, action)


## The game started again: the project's bindings, then the saved ones, then the pads'.
func _restart(pads: Dictionary) -> void:
	PlayerConfig.config_file = null
	InputMap.load_from_project_settings()
	AppSettings.set_inputs_from_config()
	ControllerDefaults.apply_for(pads)


## A player with [param pads] plugged in binds a button of [param device] to comms.
func _bind_comms(pads: Dictionary, device: int, index := JOY_BUTTON_X) -> void:
	_restart(pads)
	bindings.assign(_button(index, device), &"comms")


func test_a_stick_saved_as_device_1_works_as_device_0() -> void:
	_bind_comms({0: PAD, 1: STICK}, 1)
	_restart({0: STICK, 1: PAD})
	assert_true(_does(0, JOY_BUTTON_X, &"comms"), "the stick")
	assert_false(_does(1, JOY_BUTTON_X, &"comms"), "not the gamepad that has its number now")
	assert_true(_does(1, JOY_BUTTON_X, &"fire_secondary"), "the gamepad keeps its default")


func test_a_stick_works_alone_after_the_gamepad_is_gone() -> void:
	_bind_comms({0: PAD, 1: STICK}, 1)
	_restart({0: STICK})
	assert_true(_does(0, JOY_BUTTON_X, &"comms"))


func test_an_unplugged_sticks_binding_waits_for_it() -> void:
	_bind_comms({0: STICK}, 0, JOY_BUTTON_Y)
	_restart({0: PAD})
	assert_false(_does(0, JOY_BUTTON_Y, &"comms"), "not on the gamepad with its number")
	assert_true(_does(0, JOY_BUTTON_Y, &"radial_menu"), "the gamepad keeps its default")
	bindings.assign(_key(KEY_J), &"comms")
	_restart({0: PAD, 1: STICK})
	assert_true(_does(1, JOY_BUTTON_Y, &"comms"), "back, though comms was saved without it")
	assert_false(_does(0, JOY_BUTTON_Y, &"comms"))


func test_a_stick_plugged_in_again_while_playing() -> void:
	_bind_comms({0: PAD, 1: STICK}, 1)
	ControllerDefaults.apply_for({0: PAD})
	ControllerDefaults.apply_for({})
	ControllerDefaults.apply_for({0: STICK})
	ControllerDefaults.apply_for({0: STICK, 1: PAD})
	assert_true(_does(0, JOY_BUTTON_X, &"comms"))
	assert_false(_does(1, JOY_BUTTON_X, &"comms"))


func test_two_sticks_that_swap_numbers_keep_their_own() -> void:
	_bind_comms({0: STICK, 1: LEFT_STICK}, 0)
	bindings.assign(_button(JOY_BUTTON_Y, 1), &"target_next")
	_restart({0: LEFT_STICK, 1: STICK})
	assert_true(_does(1, JOY_BUTTON_X, &"comms"))
	assert_false(_does(0, JOY_BUTTON_X, &"comms"))
	assert_true(_does(0, JOY_BUTTON_Y, &"target_next"))
	assert_false(_does(1, JOY_BUTTON_Y, &"target_next"))


func test_two_sticks_of_the_same_name_both_keep_working() -> void:
	_bind_comms({0: STICK, 1: STICK}, 0)
	bindings.assign(_button(JOY_BUTTON_Y, 1), &"target_next")
	_restart({0: PAD, 1: STICK, 2: STICK})
	assert_true(_does(1, JOY_BUTTON_X, &"comms"), "the first of them")
	assert_true(_does(2, JOY_BUTTON_Y, &"target_next"), "the second")


func test_a_saved_action_keeps_the_sticks_own_default() -> void:
	# Binding a key saves all of an action's inputs, the stick's axis with its number.
	_restart({0: PAD, 1: STICK})
	bindings.assign(_key(KEY_J), &"left_rotation")
	_restart({0: STICK, 1: PAD})
	var axes := InputMap.action_get_events(&"left_rotation").filter(func(e: InputEvent) -> bool:
			return e is InputEventJoypadMotion)
	assert_eq(axes.map(func(e: InputEvent) -> int: return e.device), [0, 1], "one each")


## Bindings saved before the game wrote down which stick had which number.
func _saved_before(device: int) -> void:
	var events: Array[InputEvent] = [_key(KEY_C), _button(JOY_BUTTON_X, device)]
	AppSettings.set_config_input_events(&"comms", events)


func test_an_old_save_stays_with_the_stick_of_that_number() -> void:
	_saved_before(1)
	_restart({0: PAD, 1: STICK})
	assert_true(_does(1, JOY_BUTTON_X, &"comms"))
	_restart({0: STICK, 1: PAD})
	assert_true(_does(0, JOY_BUTTON_X, &"comms"), "and follows it from then on")
	assert_false(_does(1, JOY_BUTTON_X, &"comms"))


func test_an_old_save_goes_to_the_only_stick() -> void:
	_saved_before(1)
	_restart({0: STICK, 1: PAD})
	assert_true(_does(0, JOY_BUTTON_X, &"comms"))
	assert_true(_does(1, JOY_BUTTON_X, &"fire_secondary"), "the gamepad keeps its default")


func test_an_old_save_survives_a_start_without_the_stick() -> void:
	_saved_before(0)
	_restart({0: PAD})
	_restart({0: PAD, 1: STICK})
	assert_true(_does(1, JOY_BUTTON_X, &"comms"))


func test_an_old_save_waits_while_two_sticks_could_own_it() -> void:
	_saved_before(2)
	_restart({0: STICK, 1: LEFT_STICK, 2: PAD})
	for device in 3:
		assert_false(_does(device, JOY_BUTTON_X, &"comms"), str(device))
	_restart({0: LEFT_STICK})
	assert_true(_does(0, JOY_BUTTON_X, &"comms"))


func test_unplugging_one_of_two_twins_leaves_the_other_alone() -> void:
	_bind_comms({0: STICK, 1: STICK}, 0)
	bindings.assign(_button(JOY_BUTTON_Y, 1), &"target_next")
	for pads: Dictionary in [{1: STICK}, {0: STICK, 1: STICK}]:
		ControllerDefaults.apply_for(pads)
		assert_true(_does(1, JOY_BUTTON_Y, &"target_next"))
		assert_false(_does(1, JOY_BUTTON_X, &"comms"))
	assert_true(_does(0, JOY_BUTTON_X, &"comms"))


func test_a_gamepads_saved_default_is_not_the_sticks_that_got_its_number() -> void:
	_restart({0: PAD, 1: STICK})
	bindings.assign(_key(KEY_J), &"target_next")
	for pads: Dictionary in [{0: STICK}, {0: STICK, 1: PAD}]:
		_restart(pads)
		assert_false(_does(0, JOY_BUTTON_RIGHT_SHOULDER, &"target_next"))
	assert_true(_does(1, JOY_BUTTON_RIGHT_SHOULDER, &"target_next"))


func test_a_gamepad_can_get_a_button_an_unplugged_stick_has() -> void:
	_bind_comms({0: STICK}, 0, JOY_BUTTON_MISC1)
	_restart({0: PAD})
	bindings.bind({kind = &"button", index = JOY_BUTTON_MISC1}, &"comms")
	assert_true(_does(0, JOY_BUTTON_MISC1, &"comms"))


func test_a_gamepad_players_saves_are_not_taken_for_an_old_sticks() -> void:
	_restart({0: PAD})
	bindings.assign(_key(KEY_J), &"target_next")
	_restart({0: STICK})
	ControllerDefaults.apply_for({0: STICK, 1: PAD})
	assert_false(_does(0, JOY_BUTTON_RIGHT_SHOULDER, &"target_next"))
	assert_true(_does(1, JOY_BUTTON_RIGHT_SHOULDER, &"target_next"))


func test_an_old_saves_input_both_kinds_have_goes_to_both() -> void:
	# Button 0 fires on a stick and on a gamepad: nothing says whose the saved one was.
	for first: Dictionary in [{0: PAD, 1: STICK}, {0: PAD}]:
		PlayerConfig.config_file = ConfigFile.new()
		var events: Array[InputEvent] = [_key(KEY_J), _button(JOY_BUTTON_A, 0)]
		AppSettings.set_config_input_events(&"fire_primary", events)
		_restart(first)
		_restart({0: PAD, 1: STICK})
		assert_true(_does(0, JOY_BUTTON_A, &"fire_primary"), "gamepad, first with %s" % first)
		assert_true(_does(1, JOY_BUTTON_A, &"fire_primary"), "stick, first with %s" % first)


func test_two_old_sticks_are_not_merged_when_one_is_plugged_in() -> void:
	_saved_before(0)
	var events: Array[InputEvent] = [_button(JOY_BUTTON_Y, 1)]
	AppSettings.set_config_input_events(&"trade", events)
	for i in 2:
		_restart({0: STICK})
		assert_true(_does(0, JOY_BUTTON_X, &"comms"))
		assert_false(_does(0, JOY_BUTTON_Y, &"trade"), "the other stick's")
	_restart({0: STICK, 1: LEFT_STICK})
	assert_true(_does(1, JOY_BUTTON_Y, &"trade"))


func test_a_gamepads_bindings_leave_an_unplugged_sticks_alone() -> void:
	_bind_comms({0: STICK}, 0, JOY_BUTTON_MISC1)
	_restart({0: PAD})
	var slot := {kind = &"button", index = JOY_BUTTON_MISC1}
	assert_eq(bindings.actions_on(slot), [] as Array[StringName], "the picture doesn't show it")
	assert_eq(bindings.clashes(ControllerBindings.make_event(slot), &"trade"), [] as Array[StringName])
	bindings.bind(slot, &"trade")
	bindings.bind(slot, &"")
	_restart({0: STICK})
	assert_true(_does(0, JOY_BUTTON_MISC1, &"comms"))


func test_the_list_has_no_entry_for_an_unplugged_sticks() -> void:
	_bind_comms({0: STICK}, 0, JOY_BUTTON_MISC1)
	_restart({0: LEFT_STICK})
	bindings.assign(_button(JOY_BUTTON_Y, 0), &"comms")
	var table: Script = load("res://ui/options/scenes/menus/options_menu/input/input_bindings_table.gd")
	var list: InputActionsDeviceTable = autofree(table.new())
	list.action_group_input_devices = [4, 4] as Array[int]
	var events := InputMap.action_get_events(&"comms")
	var columns := events.map(func(e: InputEvent) -> int: return list._get_available_event_device_group(e, events))
	assert_eq(columns, [-1, -1, 0], "the key, the absent stick's, the new one")


func test_a_gamepads_saved_default_comes_back_with_it() -> void:
	_restart({0: PAD, 1: STICK})
	bindings.assign(_key(KEY_J), &"target_next")
	ControllerDefaults.apply_for({1: STICK})
	ControllerDefaults.apply_for({0: PAD, 1: STICK})
	assert_true(_does(0, JOY_BUTTON_RIGHT_SHOULDER, &"target_next"))
