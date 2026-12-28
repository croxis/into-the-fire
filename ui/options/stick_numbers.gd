extends RefCounted
## Keeps the player's saved bindings on the flight stick they were made on. Godot saves an
## input with its device number, and hands out the lowest free one as things are plugged in,
## so the same stick can have another number at the next start.
##
## Beside the saved bindings is a list of which stick had which number, by name. follow()
## compares it with what is plugged in and renumbers the saved bindings to match, so the
## saved numbers are always today's and nothing else has to know. A stick that isn't there
## gets a number no device can have (from WAITING up): its bindings are kept, and a gamepad
## that got its number can't press them.

## {device number: stick's name}, in PlayerConfig. "" is one saved before this list was kept,
## that no stick plugged in since could be told to be.
const SECTION := "input"
const KEY := "stick_numbers"

## Godot has 16 devices at most. A gamepad's saved input waits here if a stick has its number
## and no gamepad is plugged in.
const GAMEPAD_WAITING := 99
## From here up no number is a device's: first the unknown sticks' (their old number added,
## which may tell yet), then the known ones'.
const WAITING := 100
const KNOWN_WAITING := 200


## Whether an input on [param device] is a flight stick's, plugged in or not.
static func is_sticks(device: int, sticks: Array[int]) -> bool:
	return device in sticks or device >= WAITING


## Renumbers the saved bindings, in PlayerConfig and the InputMap, for the devices plugged in
## now. [param defaults] are the gamepads' own, {action: slot} (ControllerDefaults).
static func follow(sticks: Dictionary[int, String], gamepads: Array[int], defaults: Dictionary) -> void:
	var known: Dictionary = PlayerConfig.get_config(SECTION, KEY, {})
	var is_first := not PlayerConfig.has_section_key(SECTION, KEY)
	if is_first:
		known = _unknown_sticks(sticks, defaults)
		if sticks.is_empty() and not known.is_empty():
			return  # Can't tell whose they are yet: leave all as it is.
	var moves := _moves(known, sticks)
	for device in _saved_devices():
		var is_gamepads := device >= 0 and device <= GAMEPAD_WAITING and not device in known
		if is_gamepads and (device in sticks or device == GAMEPAD_WAITING):
			moves[device] = GAMEPAD_WAITING if gamepads.is_empty() else gamepads[0]
	_renumber(moves)

	var numbers := {}
	var used := _saved_devices()
	for device: int in known:
		if moves[device] in used:
			numbers[moves[device]] = known[device]
	if is_first:
		for device in _share_defaults(sticks, defaults):
			numbers[device] = ""
	numbers.merge(sticks, true)
	if is_first or numbers != PlayerConfig.get_config(SECTION, KEY, {}):
		PlayerConfig.set_config(SECTION, KEY, numbers)


## Bindings from before the list was kept: the numbers that are a stick's now, or have an
## input that isn't a gamepad's default. Those are saved too, when an action's key is changed.
static func _unknown_sticks(sticks: Dictionary[int, String], defaults: Dictionary) -> Dictionary:
	var known := {}
	for action in _saved_actions():
		for event: InputEvent in AppSettings.get_config_input_events(action, []):
			if not _is_pads(event) or event.device < 0:
				continue
			var is_default: bool = action in defaults and ControllerBindings.slot_matches(defaults[action], event)
			if event.device in sticks or not is_default:
				known[event.device] = ""
	return known


## Some inputs are a stick's own in the project and a gamepad's default too (to steer, to
## fire). When one was saved before the list was kept, and by its number isn't a stick's,
## both get it: here the sticks, or the next one plugged in, and from ControllerDefaults the
## gamepads. Returns the numbers given out.
static func _share_defaults(sticks: Dictionary[int, String], defaults: Dictionary) -> Array[int]:
	var given: Array[int] = []
	for action in _saved_actions():
		if not action in defaults or not InputMap.has_action(action):
			continue
		var has_slot := func(e: InputEvent) -> bool: return ControllerBindings.slot_matches(defaults[action], e)
		var events: Array = AppSettings.get_config_input_events(action, []).filter(func(e: InputEvent) -> bool:
				return has_slot.call(e) and e.device >= 0)
		if events.is_empty() or events.any(func(e: InputEvent) -> bool: return is_sticks(e.device, sticks.keys())) \
				or not ProjectSettings.get_setting("input/" + action).events.any(has_slot):
			continue
		var to: Array[int] = sticks.keys()
		if to.is_empty():
			to = [WAITING + events[0].device]
		given.append_array(to)
		var saved: Array = AppSettings.get_config_input_events(action, []).duplicate()
		for device in to:
			var copy: InputEvent = events[0].duplicate()
			copy.device = device
			saved.append(copy)
			InputMap.action_add_event(action, copy)
		AppSettings.set_config_input_events(action, saved)
	return given


## The new number of each stick in [param known].
static func _moves(known: Dictionary, sticks: Dictionary[int, String]) -> Dictionary[int, int]:
	var moves: Dictionary[int, int] = {}
	var numbers := known.keys()
	numbers.sort()
	var free: Array[int] = sticks.keys()
	free.sort()
	# Sticks of one name differ only by their order. But when one of them was or is unplugged,
	# the others are still where they were.
	for device: int in numbers:
		var name: String = known[device]
		var twins := numbers.filter(func(n: int) -> bool: return known[n] == name)
		if name != "" and device in free and sticks[device] == name \
				and (twins.max() >= WAITING or twins.size() > sticks.values().count(name)):
			moves[device] = device
			free.erase(device)
	var next_waiting := KNOWN_WAITING
	for device: int in numbers:
		if device in moves or known[device] == "":
			continue
		for stick in free:
			if sticks[stick] == known[device]:
				moves[device] = stick
				free.erase(stick)
				break
		if not device in moves:
			while next_waiting in known or next_waiting in moves.values():
				next_waiting += 1
			moves[device] = device if device >= WAITING else next_waiting
			next_waiting += 1
	# An unknown stick's go to the stick with its old number, else to the only one there is;
	# but not to one that has bindings of its own: then they are likely another's.
	var used := _saved_devices()
	var taken: Array[int] = []
	for device in moves:
		if device in used:
			taken.append(moves[device])
	var unknown := numbers.filter(func(n: int) -> bool: return known[n] == "")
	for by_number: bool in [true, false]:
		for device: int in unknown:
			var old := device - WAITING if device >= WAITING else device
			var stick: int = old if by_number else (sticks.keys()[0] if sticks.size() == 1 else -1)
			if not device in moves and stick in sticks and not stick in taken:
				moves[device] = stick
				taken.append(stick)
			elif not device in moves and not by_number:
				moves[device] = WAITING + old
	return moves


static func _renumber(moves: Dictionary[int, int]) -> void:
	for action in _saved_actions():
		var saved: Array = AppSettings.get_config_input_events(action, [])
		var moved := _moved(saved, moves)
		if moved != saved:
			AppSettings.set_config_input_events(action, moved)
		if not InputMap.has_action(action):
			continue
		var events := _moved(InputMap.action_get_events(action), moves)
		InputMap.action_erase_events(action)
		for event: InputEvent in events:
			InputMap.action_add_event(action, event)


## [param events] with their new numbers; copies, as the InputMap and the config share them.
static func _moved(events: Array, moves: Dictionary[int, int]) -> Array:
	var out := []
	for event: InputEvent in events:
		if _is_pads(event) and moves.get(event.device, event.device) != event.device:
			event = event.duplicate()
			event.device = moves[event.device]
		if not out.any(func(e: InputEvent) -> bool: return e.device == event.device and e.is_match(event)):
			out.append(event)
	return out


static func _saved_actions() -> PackedStringArray:
	return PlayerConfig.get_section_keys(AppSettings.INPUT_SECTION)


static func _saved_devices() -> Array[int]:
	var devices: Array[int] = []
	for action in _saved_actions():
		for event: InputEvent in AppSettings.get_config_input_events(action, []):
			if _is_pads(event) and not event.device in devices:
				devices.append(event.device)
	return devices


static func _is_pads(event: InputEvent) -> bool:
	return event is InputEventJoypadButton or event is InputEventJoypadMotion
