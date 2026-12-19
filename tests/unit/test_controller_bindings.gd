extends GutTest
## The per-device keybinding screen's logic: which layout a pad gets, which
## action sits on which pad input, and rebinding through the InputMap.

const ACTION_A := &"zz_test_bindings_a"
const ACTION_B := &"zz_test_bindings_b"
## An input no real action uses, so these tests never touch the game's own bindings.
const SLOT := {label = "", kind = &"button", index = JOY_BUTTON_MISC1}
const OTHER_SLOT := {label = "", kind = &"button", index = JOY_BUTTON_PADDLE1}

var bindings: ControllerBindings


func before_each() -> void:
	bindings = ControllerBindings.new()
	bindings.persist = false
	for action in [ACTION_A, ACTION_B]:
		InputMap.add_action(action)
		InputMap.action_add_event(action, _key(KEY_F13 if action == ACTION_A else KEY_F14))


func after_each() -> void:
	for action in [ACTION_A, ACTION_B]:
		if InputMap.has_action(action):
			InputMap.erase_action(action)


func _key(code: Key) -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = code
	return key


func test_pads_get_the_layout_of_their_maker() -> void:
	assert_eq(ControllerLayouts.layout_for_joy_name("PS5 Controller"), ControllerLayouts.PLAYSTATION)
	assert_eq(ControllerLayouts.layout_for_joy_name("Sony DualSense"), ControllerLayouts.PLAYSTATION)
	assert_eq(ControllerLayouts.layout_for_joy_name("Nintendo Switch Pro Controller"), ControllerLayouts.SWITCH)
	assert_eq(ControllerLayouts.layout_for_joy_name("Xbox 360 Controller"), ControllerLayouts.XBOX)


func test_an_unknown_pad_gets_the_xbox_layout() -> void:
	assert_eq(ControllerLayouts.layout_for_joy_name("Steam Virtual Gamepad"), ControllerLayouts.XBOX)
	assert_eq(ControllerLayouts.layout_for_joy_name(""), ControllerLayouts.XBOX)


func test_flight_sticks_get_the_stick_layout() -> void:
	for joy_name in ["Sim (C) Alex Oz 2023 VKBsim Gladiator EVO R", "T.16000M Joystick",
			"Thrustmaster HOTAS Warthog", "Saitek X52 Flight Control System", "Logitech Extreme 3D Pro"]:
		assert_eq(ControllerLayouts.layout_for_joy_name(joy_name), ControllerLayouts.STICK, joy_name)
	assert_eq(ControllerLayouts.layout_for_joy_name("Xbox Wireless Controller"), ControllerLayouts.XBOX)


func test_no_two_controls_share_an_input() -> void:
	for id in ControllerLayouts.layout_ids():
		var owner_of := {}
		for control: Dictionary in ControllerLayouts.get_layout(id).controls:
			for slot: Dictionary in control.slots:
				var key := "button %d" % slot.index if slot.kind == &"button" else "axis %d%+d" % [slot.axis, slot.sign]
				assert_false(owner_of.has(key), "%s: %s is on both %s and %s" % [id, key, owner_of.get(key), control.id])
				owner_of[key] = control.id


func test_every_layout_is_complete() -> void:
	for id in ControllerLayouts.layout_ids():
		var layout := ControllerLayouts.get_layout(id)
		assert_not_null(load(layout.picture), "%s: picture loads" % id)
		var seen := {}
		for control: Dictionary in layout.controls:
			assert_false(seen.has(control.id), "%s: %s listed once" % [id, control.id])
			seen[control.id] = true
			assert_false(control.slots.is_empty(), "%s: %s has an input" % [id, control.id])
			var a: Vector2 = control.anchor
			assert_true(a.x >= 0.0 and a.x <= 64.0 and a.y >= 0.0 and a.y <= 64.0,
					"%s: %s is on the picture" % [id, control.id])


func test_the_face_buttons_keep_godots_positions_whatever_is_printed_on_them() -> void:
	# Button 0 is the bottom button: A on Xbox, Cross on PlayStation, B on Switch.
	var names := {}
	for id in ControllerLayouts.layout_ids():
		for control: Dictionary in ControllerLayouts.get_layout(id).controls:
			if control.id == &"south":
				assert_eq(control.slots[0].index, JOY_BUTTON_A)
				names[id] = control.name
	assert_eq(names, {&"xbox": "A", &"playstation": "Cross", &"switch": "B"})


func test_a_slot_matches_only_its_own_input() -> void:
	var press := InputEventJoypadButton.new()
	press.button_index = JOY_BUTTON_MISC1
	assert_true(ControllerBindings.slot_matches(SLOT, press))
	assert_false(ControllerBindings.slot_matches(OTHER_SLOT, press))
	var up := {label = "Up", kind = &"axis", axis = JOY_AXIS_LEFT_Y, sign = -1}
	var push := InputEventJoypadMotion.new()
	push.axis = JOY_AXIS_LEFT_Y
	push.axis_value = -0.8
	assert_true(ControllerBindings.slot_matches(up, push), "pushed up")
	push.axis_value = 0.8
	assert_false(ControllerBindings.slot_matches(up, push), "pushed down is the other slot")
	assert_false(ControllerBindings.slot_matches(up, _key(KEY_A)), "a key is not a pad input")


func test_binding_an_input_to_an_action() -> void:
	assert_eq(bindings.bind(SLOT, ACTION_A), "")
	assert_eq(bindings.actions_on(SLOT), [ACTION_A] as Array[StringName])
	var made := bindings.bind(SLOT, ACTION_A)
	assert_eq(made, "", "binding it again is harmless")
	var count := 0
	for event in InputMap.action_get_events(ACTION_A):
		if ControllerBindings.slot_matches(SLOT, event):
			count += 1
	assert_eq(count, 1, "and adds no second copy")


func test_rebinding_an_input_moves_it_to_the_new_action() -> void:
	bindings.bind(SLOT, ACTION_A)
	assert_eq(bindings.bind(SLOT, ACTION_B), "")
	assert_eq(bindings.actions_on(SLOT), [ACTION_B] as Array[StringName])
	assert_eq(InputMap.action_get_events(ACTION_A).size(), 1, "A keeps its key")


func test_an_action_is_never_left_without_an_input() -> void:
	InputMap.action_erase_events(ACTION_A)
	InputMap.action_add_event(ACTION_A, ControllerBindings.make_event(SLOT))
	var problem := bindings.bind(SLOT, ACTION_B)
	assert_ne(problem, "", "refused: it is A's only input")
	assert_eq(bindings.actions_on(SLOT), [ACTION_A] as Array[StringName], "nothing changed")
	assert_eq(bindings.bind(SLOT, &""), problem, "clearing it is refused too")


func test_unbinding_leaves_the_input_free() -> void:
	bindings.bind(SLOT, ACTION_A)
	assert_eq(bindings.bind(SLOT, &""), "")
	assert_true(bindings.actions_on(SLOT).is_empty())


func test_two_slots_are_independent() -> void:
	bindings.bind(SLOT, ACTION_A)
	bindings.bind(OTHER_SLOT, ACTION_A)
	bindings.bind(SLOT, ACTION_B)
	assert_eq(bindings.actions_on(OTHER_SLOT), [ACTION_A] as Array[StringName])


func test_a_controls_summary_lists_its_bound_slots() -> void:
	var control := {slots = [
		{label = "Up", kind = &"button", index = JOY_BUTTON_MISC1},
		{label = "Down", kind = &"button", index = JOY_BUTTON_PADDLE1},
	]}
	assert_true(bindings.summary(control).is_empty())
	bindings.bind(control.slots[1], ACTION_B)
	var lines := bindings.summary(control)
	assert_eq(lines.size(), 1)
	assert_eq(lines[0].label, "Down")
	assert_eq(lines[0].actions, [ACTION_B] as Array[StringName])


func test_one_page_per_device_with_keyboard_first() -> void:
	var pages := DeviceBindingsMenu.pages_for({0: "PS5 Controller", 1: "Xbox 360 Controller"})
	assert_eq(pages.size(), 3)
	assert_eq(pages[0].kind, &"keyboard")
	assert_eq(pages[1].layout, ControllerLayouts.PLAYSTATION)
	assert_eq(pages[2].layout, ControllerLayouts.XBOX)


func test_with_no_pad_there_is_still_a_gamepad_page_to_look_at() -> void:
	var pages := DeviceBindingsMenu.pages_for({})
	assert_eq(pages.size(), 2)
	assert_eq(pages[1].kind, &"gamepad")


func test_a_flight_stick_is_listed_not_drawn_with_callouts() -> void:
	var layout := ControllerLayouts.get_layout(ControllerLayouts.STICK)
	assert_true(layout.get("list", false))
	assert_true(layout.controls.is_empty())
	assert_not_null(load(layout.picture))
	for id in [ControllerLayouts.XBOX, ControllerLayouts.PLAYSTATION, ControllerLayouts.SWITCH]:
		assert_false(ControllerLayouts.get_layout(id).get("list", false), "%s keeps its callouts" % id)


func test_the_menu_builds_and_steps_between_pages() -> void:
	var menu := DeviceBindingsMenu.new()
	menu.keyboard_scene_path = ""
	add_child_autofree(menu)
	await wait_process_frames(2)
	assert_eq(menu._pages.size(), 1 + maxi(Input.get_connected_joypads().size(), 1))
	assert_false(menu._diagram.visible, "starts on the keyboard page")
	menu._step(1)
	assert_true(menu._diagram.visible)
	if menu._diagram.visible:
		assert_eq(menu._diagram.get_child_count(), menu._diagram.layout.controls.size() + 1,
				"a label per control and the picture")
	menu._step(-1)
	assert_false(menu._diagram.visible)


func test_pressing_a_control_opens_its_editor_with_the_current_action() -> void:
	var menu := DeviceBindingsMenu.new()
	menu.keyboard_scene_path = ""
	menu.bindings.persist = false
	add_child_autofree(menu)
	await wait_process_frames(2)
	var slot := {label = "", kind = &"button", index = JOY_BUTTON_MISC1}
	menu.bindings.bind(slot, ACTION_B)
	menu._open_editor({name = "Test", slots = [slot]})
	var chosen: StringName = menu._action_picker.get_item_metadata(menu._action_picker.selected)
	assert_eq(chosen, ACTION_B)
	assert_false(menu._slot_picker.visible, "one input: no slot choice")
	menu._action_picker.select(0)
	menu._on_edit_confirmed()
	assert_true(menu.bindings.actions_on(slot).is_empty(), "confirming '(nothing)' unbinds it")


func test_the_main_menus_keybindings_button_opens_the_screen() -> void:
	var menu: Control = load("res://ui/main_menu/main_menu.tscn").instantiate()
	# Not added to the tree: its _ready applies window settings. Build the screen as the button would.
	var screen: Control = menu._make_keybindings_screen()
	var found := screen.find_children("*", "DeviceBindingsMenu", true, false)
	assert_eq(found.size(), 1, "the screen holds the per-device menu")
	screen.free()
	menu.free()
