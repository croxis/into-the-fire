extends RefCounted
## How far each controller axis has to move for how much of an action: deadzone, curve, the
## travel that gives full, invert, and where an axis is zero.
##
## Flight controls are read here, not with Input.get_axis: Godot has one deadzone for an
## action, shared by all its inputs, and no curve or invert. A thumbstick needs a wide
## deadzone, as it rests off its middle; a flight stick hardly any.
##
## Saved by the controller's name, as a stick's bindings are (StickNumbers): two of one name
## share their settings.

const SECTION := "input"
## {controller's name: {axis: {setting: value}}}, in PlayerConfig.
const KEY := "axis_tuning"
## The Invert pitch box gamepads had before each axis had its own invert (2026-12-29). One
## ticked then still turns a gamepad's pitch round, until that axis is set or reset.
const OLD_INVERT_PITCH_KEY := "invert_pitch"

## Where an axis gives nothing. MIDDLE: it has two directions. LOW and HIGH: a lever with one,
## that starts at its low (-1) or high (+1) end and works the input bound to its other end.
enum Zero { MIDDLE, LOW, HIGH }

const DEFAULTS := {"deadzone": 0.03, "curve": 1.0, "full_at": 1.0, "invert": false, "zero": Zero.MIDDLE}
## The twist and levers: they come back to their middle less exactly, or have none to feel.
const OTHER_AXIS_DEADZONE := 0.05
const _THUMBSTICK := {"deadzone": 0.15, "curve": 1.5, "full_at": 1.0, "invert": false, "zero": Zero.MIDDLE}
const _TRIGGER := {"deadzone": 0.05, "curve": 1.0, "full_at": 1.0, "invert": false, "zero": Zero.MIDDLE}


## From -1 to 1, what the player asks for with two opposite actions.
static func axis(negative: StringName, positive: StringName) -> float:
	return _strength(positive) - _strength(negative)


## What an axis at [param raw] (-1 to 1) gives with [param tuning].
static func shape(raw: float, tuning: Dictionary) -> float:
	# Godot says exactly 0 for an axis that has not moved since the start, wherever it is, and
	# never for one that has. A lever with its zero at an end would be at half.
	if raw == 0.0:
		return 0.0
	var value := -raw if tuning.invert else raw
	match tuning.zero:
		Zero.LOW: value = (value + 1.0) / 2.0
		Zero.HIGH: value = (value - 1.0) / 2.0
	var travel := clampf(inverse_lerp(tuning.deadzone, maxf(tuning.full_at, tuning.deadzone + 0.01), absf(value)), 0.0, 1.0)
	return signf(value) * pow(travel, tuning.curve)


## The settings of [param axis_index] on the device called [param joy_name].
static func tuning_of(joy_name: String, axis_index: int) -> Dictionary:
	var tuning := _defaults(joy_name, axis_index)
	var saved: Dictionary = PlayerConfig.get_config(SECTION, KEY, {})
	tuning.merge(saved.get(joy_name, {}).get(axis_index, {}), true)
	return tuning


static func _defaults(joy_name: String, axis_index: int) -> Dictionary:
	if is_stick(joy_name):
		var tuning := DEFAULTS.duplicate()
		if axis_index > JOY_AXIS_LEFT_Y:
			tuning.deadzone = OTHER_AXIS_DEADZONE
		return tuning
	if is_trigger(joy_name, axis_index):
		return _TRIGGER.duplicate()
	var thumbstick := _THUMBSTICK.duplicate()
	if axis_index == JOY_AXIS_LEFT_Y:
		thumbstick.invert = PlayerConfig.get_config(SECTION, OLD_INVERT_PITCH_KEY, false) == true
	return thumbstick


## Whether it is a gamepad's trigger, which has one direction: there is nothing to turn round.
static func is_trigger(joy_name: String, axis_index: int) -> bool:
	return axis_index in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT] and not is_stick(joy_name)


static func set_tuning(joy_name: String, axis_index: int, setting: String, value: Variant) -> void:
	var saved: Dictionary = PlayerConfig.get_config(SECTION, KEY, {}).duplicate(true)
	saved.get_or_add(joy_name, {}).get_or_add(axis_index, {})[setting] = value
	PlayerConfig.set_config(SECTION, KEY, saved)


## Back to the defaults, for every axis of a controller.
static func reset(joy_name: String) -> void:
	var saved: Dictionary = PlayerConfig.get_config(SECTION, KEY, {}).duplicate(true)
	saved.erase(joy_name)
	if _defaults(joy_name, JOY_AXIS_LEFT_Y).invert:  # From the old box, which other gamepads keep.
		saved[joy_name] = {int(JOY_AXIS_LEFT_Y): {"invert": false}}
	PlayerConfig.set_config(SECTION, KEY, saved)


static func is_stick(joy_name: String) -> bool:
	return ControllerLayouts.layout_for_joy_name(joy_name) == ControllerLayouts.STICK


static func _strength(action: StringName) -> float:
	var most := 0.0
	for event in InputMap.action_get_events(action):
		var motion := event as InputEventJoypadMotion
		if motion == null:
			if _is_down(event):
				return 1.0
			continue
		for device in _devices(event):
			var raw := Input.get_joy_axis(device, motion.axis)
			if raw != 0.0:
				var value := shape(raw, tuning_of(Input.get_joy_name(device), motion.axis))
				most = maxf(most, value * signf(motion.axis_value))
	return most


## The devices [param event] is for: -1 is any.
static func _devices(event: InputEvent) -> Array[int]:
	return Input.get_connected_joypads() if event.device == -1 else [event.device] as Array[int]


static func _is_down(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return _devices(event).any(func(device: int) -> bool:
				return Input.is_joy_button_pressed(device, event.button_index))
	if event is InputEventMouseButton:
		return Input.is_mouse_button_pressed(event.button_index)
	var key := event as InputEventKey
	if key == null:
		return false
	for modifier: Array in [[key.shift_pressed, KEY_SHIFT], [key.ctrl_pressed, KEY_CTRL], [key.alt_pressed, KEY_ALT]]:
		if modifier[0] and not Input.is_key_pressed(modifier[1]):
			return false
	if key.physical_keycode != KEY_NONE:
		return Input.is_physical_key_pressed(key.physical_keycode)
	return Input.is_key_pressed(key.keycode)
