class_name ControllerBindings
extends "res://ui/options/input_bindings.gd"
## Reads and changes which action a gamepad input is bound to, through Godot's
## InputMap. What is in use, and saving, are its base's (InputBindings).
##
## Events made here use device -1, which matches any connected pad: bindings are
## per input type (gamepad), not per physical pad. Keeping a separate set for each
## pad model would need a profile per GUID swapped into the InputMap, which this
## class does not do.
##
## Only the game's own actions are listed; Godot's built-in `ui_*` actions are left
## alone, as in the addon's other keybinding tables.

## Where the pitch flip is kept (PlayerConfig, user://player_config.cfg).
const INVERT_SECTION := "input"
const INVERT_PITCH_KEY := "invert_pitch"


## Whether the player flipped the stick's pitch: pushing down points the nose
## up. Off by default. One setting for every pad, as the bindings are.
static func invert_pitch() -> bool:
	return PlayerConfig.get_config(INVERT_SECTION, INVERT_PITCH_KEY, false) == true


static func set_invert_pitch(on: bool) -> void:
	PlayerConfig.set_config(INVERT_SECTION, INVERT_PITCH_KEY, on)


## The pitch input the ship gets from the stick's up/down axis (`up_rotation`,
## `down_rotation`), flipped when the player asked for it. Called where the
## pilot's input is gathered, so the server only ever sees the flipped value.
static func pitch_from_axis(value: float) -> float:
	return -value if invert_pitch() else value


## A readable name for an action, as the addon's tables show it.
static func action_title(action: StringName) -> String:
	return String(action).capitalize()


## True if `event` is the input `slot` describes (see ControllerLayouts).
static func slot_matches(slot: Dictionary, event: InputEvent) -> bool:
	if slot.kind == &"button":
		var button := event as InputEventJoypadButton
		return button != null and button.button_index == slot.index
	var motion := event as InputEventJoypadMotion
	return motion != null and motion.axis == slot.axis and signf(motion.axis_value) == float(slot.sign)


static func make_event(slot: Dictionary) -> InputEvent:
	if slot.kind == &"button":
		var button := InputEventJoypadButton.new()
		button.device = -1
		button.button_index = slot.index
		return button
	var motion := InputEventJoypadMotion.new()
	motion.device = -1
	motion.axis = slot.axis
	motion.axis_value = float(slot.sign)
	return motion


## The actions bound to `slot`, in action order; not those of a flight stick that isn't there.
func actions_on(slot: Dictionary) -> Array[StringName]:
	var found: Array[StringName] = []
	for action in actions():
		for event in InputMap.action_get_events(action):
			if slot_matches(slot, event) and event.device < StickNumbers.WAITING:
				found.append(action)
				break
	return found


## What to show on a control's label: one entry per slot that has actions,
## {label: slot label, actions: Array[StringName]}.
func summary(control: Dictionary) -> Array[Dictionary]:
	var lines: Array[Dictionary] = []
	for slot: Dictionary in control.slots:
		var bound := actions_on(slot)
		if not bound.is_empty():
			lines.append({label = slot.label, actions = bound})
	return lines


## Gives `slot` to `action`; an empty `action` leaves the slot unbound. The actions it
## clashes with lose it when `replace`, else keep it too.
func bind(slot: Dictionary, action: StringName, replace := true) -> void:
	var event := make_event(slot)
	if action != &"":
		assign(event, action, null, replace)
		return
	for other in actions_on(slot):
		remove(event, other)
