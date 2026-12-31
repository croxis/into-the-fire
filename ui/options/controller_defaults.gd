class_name ControllerDefaults
extends Node
## What a gamepad does before the player binds anything (#99; owner, 2026-12-28). The main
## menu keeps one, which does it at the start and whenever a pad is plugged in or out.
##
## project.godot's pad bindings are a flight stick's: thrust is on axis 2, a stick's
## throttle lever, but a gamepad's right stick sideways. The two can't share one set, so
## each gamepad gets the set below under its own device ID, and flight sticks
## (ControllerLayouts) keep the project's. An action the player has bound themself
## (AppSettings' saved bindings) is left alone.

const StickNumbers := preload("res://ui/options/stick_numbers.gd")

## Each action's input on a gamepad: a button, or an axis with its sign. The thrust names
## are reversed: throttle_backward pushes the ship forward (InputSynchronizer).
const GAMEPAD := {
	&"left_rotation": [JOY_AXIS_LEFT_X, -1], &"right_rotation": [JOY_AXIS_LEFT_X, 1],
	&"up_rotation": [JOY_AXIS_LEFT_Y, 1], &"down_rotation": [JOY_AXIS_LEFT_Y, -1],
	&"throttle_backward": [JOY_AXIS_RIGHT_Y, -1], &"throttle_forward": [JOY_AXIS_RIGHT_Y, 1],
	&"clock_rotation": [JOY_AXIS_TRIGGER_RIGHT, 1], &"counter_rotation": [JOY_AXIS_TRIGGER_LEFT, 1],
	&"fire_primary": [JOY_BUTTON_A], &"fire_secondary": [JOY_BUTTON_X],
	&"target_next": [JOY_BUTTON_RIGHT_SHOULDER], &"target_prev": [JOY_BUTTON_LEFT_SHOULDER],
	&"radial_menu": [JOY_BUTTON_Y], &"trade": [JOY_BUTTON_B],
	&"star_map": [JOY_BUTTON_BACK],
}


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.joy_connection_changed.connect(func(_device: int, _connected: bool) -> void: apply_now())
	apply_now()


## For the pads plugged in now. Also after the bindings are reset, which reloads
## project.godot's.
static func apply_now() -> void:
	var pads := {}
	for device in Input.get_connected_joypads():
		pads[device] = Input.get_joy_name(device)
	apply_for(pads)


## For [param pads] ({device ID: name}), with the player's saved bindings: an action they
## left without any input (InputBindings.cleared) gets no default either. First puts what was
## saved for a flight stick on the number it has now (StickNumbers).
static func apply_for(pads: Dictionary) -> void:
	var sticks: Dictionary[int, String] = {}
	for device in _of_kind(pads, true):
		sticks[device] = pads[device]
	var defaults := {}
	for action: StringName in GAMEPAD:
		defaults[String(action)] = _slot(GAMEPAD[action])
	StickNumbers.follow(sticks, _of_kind(pads, false), defaults)
	ControllerBindings.apply_cleared()
	var saved := ControllerBindings.cleared()
	if PlayerConfig.has_section(AppSettings.INPUT_SECTION):
		for action in PlayerConfig.get_section_keys(AppSettings.INPUT_SECTION):
			saved.append(StringName(action))
	apply(pads, saved)


## Binds GAMEPAD's actions for [param pads] ({device ID: name}). The actions in
## [param saved] are the player's: they keep their inputs, and an input one of them has is
## no other's default. With no pad at all, a gamepad's set for any device: that is what
## the options show then.
static func apply(pads: Dictionary, saved: Array[StringName]) -> void:
	var sticks := _of_kind(pads, true)
	var gamepads := _of_kind(pads, false)
	if pads.is_empty():
		gamepads.append(-1)
	for action: StringName in GAMEPAD:
		var slot := _slot(GAMEPAD[action])
		if action in saved:
			if not pads.is_empty() and not gamepads.is_empty() and _take_default(action, slot, sticks):
				_give(action, slot, gamepads)
			continue
		InputMap.action_erase_events(action)
		for event: InputEvent in ProjectSettings.get_setting("input/" + action).events:
			for copy in _for_sticks(event, sticks, gamepads):
				InputMap.action_add_event(action, copy)
		if not _is_taken(slot, saved, sticks):
			_give(action, slot, gamepads)


## The flight sticks among [param pads], or the gamepads.
static func _of_kind(pads: Dictionary, stick: bool) -> Array[int]:
	var devices: Array[int] = []
	for device: int in pads:
		if (ControllerLayouts.layout_for_joy_name(pads[device]) == ControllerLayouts.STICK) == stick:
			devices.append(device)
	return devices


static func _give(action: StringName, slot: Dictionary, gamepads: Array[int]) -> void:
	for device in gamepads:
		var event := ControllerBindings.make_event(slot)
		event.device = device
		InputMap.action_add_event(action, event)


## Rebinding one input of an action saves them all, a gamepad's default with the device ID
## it had that day. Takes that off [param action], so it can go to the gamepads here now;
## false when the player removed it, or bound it for any device.
static func _take_default(action: StringName, slot: Dictionary, sticks: Array[int]) -> bool:
	var had := false
	for event in InputMap.action_get_events(action):
		if ControllerBindings.slot_matches(slot, event) and event.device != -1 and not StickNumbers.is_sticks(event.device, sticks):
			InputMap.action_erase_event(action, event)
			had = true
	return had


## Whether an action in [param saved] has [param slot] on a gamepad. The menus' own (ui_*)
## don't count.
static func _is_taken(slot: Dictionary, saved: Array[StringName], sticks: Array[int]) -> bool:
	return saved.any(func(action: StringName) -> bool:
			return not action.begins_with("ui_") and InputMap.has_action(action) \
					and InputMap.action_get_events(action).any(func(e: InputEvent) -> bool:
							return ControllerBindings.slot_matches(slot, e) and not StickNumbers.is_sticks(e.device, sticks)))


## The project's [param event] without the gamepads: one for any device becomes one for each
## stick, and one for a device that is a gamepad here goes to the first stick instead.
static func _for_sticks(event: InputEvent, sticks: Array[int], gamepads: Array[int]) -> Array[InputEvent]:
	if gamepads.is_empty() or not (event is InputEventJoypadButton or event is InputEventJoypadMotion):
		return [event]
	var to: Array[int] = sticks
	if event.device != -1:
		if not event.device in gamepads and not -1 in gamepads:
			return [event]
		to = sticks.slice(0, 1)
	var out: Array[InputEvent] = []
	for device in to:
		var copy := event.duplicate() as InputEvent
		copy.device = device
		out.append(copy)
	return out


static func _slot(input: Array) -> Dictionary:
	if input.size() == 1:
		return {"kind": &"button", "index": input[0]}
	return {"kind": &"axis", "axis": input[0], "sign": input[1]}
