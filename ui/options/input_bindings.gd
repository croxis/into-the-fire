extends RefCounted
## Which action has which input: the rules both pages of the key bindings screen share
## (#95; owner, 2026-12-28). Changes Godot's InputMap and saves with the options addon
## (AppSettings, in PlayerConfig).
##
## An action may be left with no input at all. The menus use Godot's own ui_* actions,
## which are never listed or changed here, so nobody can lock themselves out of them.

const StickNumbers := preload("res://ui/options/stick_numbers.gd")

## Set false in tests so they do not write the player's config.
var persist := true

## The flight sticks plugged in, by device ID. What an action has on one of these, a gamepad
## can't press (already_does).
var sticks: Array[int] = []

## Where the actions without any input are kept. The addon takes one saved with no inputs
## for one never changed, and gives it the project's again at the next start.
const CLEARED_SECTION := "input"
const CLEARED_KEY := "cleared_actions"

## The tactical camera's and the console's actions are only used in their own mode, so they
## share keys with flying without a question; the switches between modes work in all.
const _CONSOLE: Array[StringName] = [&"limbo_auto_complete_reverse", &"limbo_console_search_history"]
const _SWITCHES: Array[StringName] = [&"rts_mode_toggle", &"camera_change", &"limbo_console_toggle"]

## The flight actions that are the two directions of one axis: {the one on its + side in the
## project: [the other, what both are called]}. A flight stick's page binds them together
## (owner, 2026-12-29); keys and gamepads have an input for each. The thrust names are
## reversed: throttle_backward pushes the ship forward (InputSynchronizer).
const FLIGHT_AXES := {
	&"throttle_backward": [&"throttle_forward", "Throttle (forward / back)"],
	&"right_rotation": [&"left_rotation", "Yaw (turn left / right)"],
	&"up_rotation": [&"down_rotation", "Pitch (nose up / down)"],
	&"clock_rotation": [&"counter_rotation", "Roll (clockwise / counter)"],
}


## The game's own action names, in the order the addon lists them.
func actions() -> Array[StringName]:
	return AppSettings.get_action_names(false)


## Whether pressing one is pressing the other. A pad's binding for any device (-1) is every
## pad's; keys go by what is printed on them, with their modifiers.
static func same_input(a: InputEvent, b: InputEvent) -> bool:
	if a is InputEventKey and b is InputEventKey:
		return InputHints.key_text(a) == InputHints.key_text(b)
	if a is InputEventMouseButton and b is InputEventMouseButton:
		return a.button_index == b.button_index
	if a.device != b.device and a.device != -1 and b.device != -1:
		return false
	if a.device != b.device and maxi(a.device, b.device) >= StickNumbers.WAITING:
		return false  # An unplugged stick's: it keeps what it had.
	if a is InputEventJoypadButton and b is InputEventJoypadButton:
		return a.button_index == b.button_index
	if a is InputEventJoypadMotion and b is InputEventJoypadMotion:
		return a.axis == b.axis and signf(a.axis_value) == signf(b.axis_value)
	return false


func has_input(event: InputEvent, action: StringName) -> bool:
	return InputMap.action_get_events(action).any(same_input.bind(event))


## Whether giving [param event] to [param action] would change nothing. A binding for any
## device does change one that only a flight stick has.
func already_does(event: InputEvent, action: StringName) -> bool:
	return InputMap.action_get_events(action).any(func(held: InputEvent) -> bool:
			return same_input(held, event) and not (event.device == -1 and StickNumbers.is_sticks(held.device, sticks)))


## The other actions [param event] is in use for, that the player is asked about before
## [param action] gets it.
func clashes(event: InputEvent, action: StringName) -> Array[StringName]:
	return actions().filter(func(other: StringName) -> bool:
			return other != action and has_input(event, other) and _may_meet(action, other))


## Gives [param event] to [param action], in place of [param old] (null: beside what it has).
## The actions it clashes with lose it when [param replace], else keep it too.
func assign(event: InputEvent, action: StringName, old: InputEvent = null, replace := true) -> void:
	if already_does(event, action):
		return
	if replace:
		for other in clashes(event, action):
			remove(event, other)
	# Without the stick's own, which the new one covers.
	var events := InputMap.action_get_events(action).filter(func(held: InputEvent) -> bool:
			return held == old or not same_input(held, event))
	var at := events.find(old) if old else -1
	if at == -1:
		events.append(event)
	else:
		events[at] = event
	_set_events(action, events)
	# A gamepad's default gives way to a saved binding (ControllerDefaults), so the actions
	# that keep the input have to be saved as well.
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		for other in actions():
			if other != action and has_input(event, other):
				_save(other)


## What [param action] is called on a flight stick's page: its two directions as one.
static func stick_title(action: StringName) -> String:
	for head: StringName in FLIGHT_AXES:
		if action == head or action == FLIGHT_AXES[head][0]:
			return FLIGHT_AXES[head][1]
	return String(action).capitalize()


## The inputs of both directions of [param head] (in FLIGHT_AXES), a whole axis once.
static func axis_events(head: StringName) -> Array[InputEvent]:
	var events: Array[InputEvent] = []
	for action: StringName in [head, FLIGHT_AXES[head][0]]:
		for event in InputMap.action_get_events(action):
			if not events.any(_same_axis.bind(event)):
				events.append(event)
	return events


## Whether the axis of [param event] works both directions of [param head].
static func has_whole_axis(event: InputEvent, head: StringName) -> bool:
	return [head, FLIGHT_AXES[head][0]].all(func(action: StringName) -> bool:
			return InputMap.action_get_events(action).any(_same_axis.bind(event)))


## The other actions that use either direction of the axis [param event] is on.
func axis_clashes(event: InputEventJoypadMotion, head: StringName) -> Array[StringName]:
	var found: Array[StringName] = []
	for side: float in [-1.0, 1.0]:
		for action in clashes(_half(event, side), head):
			if action != FLIGHT_AXES[head][0] and not action in found:
				found.append(action)
	return found


## Gives the whole axis [param event] is on to both directions of [param head], in place of
## [param old] (null: beside what they have). They stay the way round they are now; the axis's
## own invert turns them (AxisTuning).
func assign_axis(event: InputEventJoypadMotion, head: StringName, old: InputEvent = null, replace := true) -> void:
	var others := axis_clashes(event, head)
	var other_half: StringName = FLIGHT_AXES[head][0]
	var side := _side(event.device, head, other_half)
	for action: StringName in [head, other_half]:
		var half := _half(event, side if action == head else -side)
		if replace:
			for other in others:
				remove(half, other)
		var events: Array[InputEvent] = []
		var at := -1
		for held in InputMap.action_get_events(action):
			if (old and _same_axis(held, old)) or _same_axis(held, event):
				at = events.size() if at == -1 else at
				if held.device == -1:  # Any stick's: the others keep it.
					for stick in sticks:
						if stick != event.device and (old == null or stick != old.device):
							var kept := held.duplicate() as InputEvent
							kept.device = stick
							events.append(kept)
			else:
				events.append(held)
		events.insert(events.size() if at == -1 else at, half)
		_set_events(action, events)
	if not replace:
		for other in others:
			_save(other)  # As in assign().


## Takes the axis or button [param event] off both directions of [param head].
func clear_axis(event: InputEvent, head: StringName) -> void:
	for action: StringName in [head, FLIGHT_AXES[head][0]]:
		_set_events(action, InputMap.action_get_events(action).filter(func(held: InputEvent) -> bool:
				return not _same_axis(held, event)))


## Which side of a stick's axis [param head] has now: 1 or -1.
static func _side(device: int, head: StringName, other_half: StringName) -> float:
	for action: StringName in [head, other_half]:
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadMotion and event.device in [-1, device]:
				return signf(event.axis_value) * (1.0 if action == head else -1.0)
	return 1.0


static func _half(event: InputEventJoypadMotion, side: float) -> InputEventJoypadMotion:
	var half := event.duplicate() as InputEventJoypadMotion
	half.axis_value = side
	return half


## Whether both are one axis, whichever way; for other inputs, whether they are the same.
static func _same_axis(a: InputEvent, b: InputEvent) -> bool:
	if a is InputEventJoypadMotion and b is InputEventJoypadMotion:
		return a.axis == b.axis and same_input(_half(a, 1.0), _half(b, 1.0))
	return same_input(a, b)


## Takes [param event] itself off [param action]: one entry of a list.
func clear(event: InputEvent, action: StringName) -> void:
	var events := InputMap.action_get_events(action)
	events.erase(event)
	_set_events(action, events)


## Takes every binding that is [param event]'s input off [param action].
func remove(event: InputEvent, action: StringName) -> void:
	_set_events(action, InputMap.action_get_events(action).filter(func(held: InputEvent) -> bool:
			return not same_input(held, event)))


## The actions the player left without any input.
static func cleared() -> Array[StringName]:
	var saved: Array[StringName] = []
	saved.assign(PlayerConfig.get_config(CLEARED_SECTION, CLEARED_KEY, []))
	return saved


## At the start, after the addon loaded the other saved bindings.
static func apply_cleared() -> void:
	for action in cleared():
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)


## For a reset to the defaults.
static func forget_cleared() -> void:
	PlayerConfig.erase_section_key(CLEARED_SECTION, CLEARED_KEY)


## Whether both can be used in the same mode.
static func _may_meet(a: StringName, b: StringName) -> bool:
	return a in _SWITCHES or b in _SWITCHES or _mode_of(a) == _mode_of(b)


static func _mode_of(action: StringName) -> StringName:
	if action.begins_with("rts_camera_") or action == &"camera_rotate":
		return &"tactical camera"
	return &"console" if action in _CONSOLE else &"flying"


func _set_events(action: StringName, events: Array[InputEvent]) -> void:
	InputMap.action_erase_events(action)
	for event in events:
		InputMap.action_add_event(action, event)
	_save(action)


func _save(action: StringName) -> void:
	if not persist:
		return
	var events := InputMap.action_get_events(action)
	var without := cleared()
	if events.is_empty() == (action in without):
		pass
	elif events.is_empty():
		without.append(action)
		PlayerConfig.set_config(CLEARED_SECTION, CLEARED_KEY, without)
	else:
		without.erase(action)
		PlayerConfig.set_config(CLEARED_SECTION, CLEARED_KEY, without)
	if events.is_empty():
		PlayerConfig.erase_section_key(AppSettings.INPUT_SECTION, action)
	else:
		AppSettings.set_config_input_events(action, events)
