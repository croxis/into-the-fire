class_name HelpTopics
extends RefCounted
## What the help panel says at each moment (#99; owner, 2026-12-27): only the controls
## useful then, MAX_ROWS at most. HelpPanel draws it; InputHints names the keys.

enum Moment { NONE, ABOARD, READY_ROOM, FLYING, HOSTILE, DOCKING, GATE, HYPERSPACE }

const MAX_ROWS := 5

## Each control: what it does, and the actions a keyboard and a pad do it with.
## A pad's thrust actions are named the wrong way round: throttle_backward is the one
## that pushes the ship forward (PlayerInput reads them as an axis, and forward is -1).
const CONTROLS := {
	&"turn": {"what": "Turn", "keys": [&"rotate_down_full", &"rotate_left_full", &"rotate_up_full", &"rotate_right_full"],
			"pad": [&"up_rotation", &"left_rotation", &"down_rotation", &"right_rotation"]},
	&"forward": {"what": "Thrust forward", "keys": [&"forward_full_thrust"], "pad": [&"throttle_backward"]},
	&"back": {"what": "Thrust back", "keys": [&"backward_full_thrust"], "pad": [&"throttle_forward"]},
	&"autobreak": {"what": "Autobreak: stop for me", "keys": [&"autobreak_toggle"]},
	&"target": {"what": "Target the next ship", "keys": [&"target_next"]},
	&"fire": {"what": "Fire", "keys": [&"fire_primary"]},
	&"subsystem": {"what": "Aim at a part of it", "keys": [&"target_subsystem"]},
	&"dock": {"what": "Comms: request docking", "keys": [&"comms"]},
	&"jump": {"what": "Comms: request jump", "keys": [&"comms"]},
}

## Each moment: its title, words (known as the hint `text`) and controls.
const TOPICS := {
	Moment.ABOARD: {"title": "Go flying", "text": &"launch", "words": ["Take the ReadyRoom, in the list", "at the top left."], "controls": []},
	Moment.READY_ROOM: {"title": "Go flying", "text": &"launch", "words": ["Click Launch."], "controls": []},
	Moment.FLYING: {"title": "Flying", "controls": [&"turn", &"forward", &"back", &"autobreak", &"target"]},
	Moment.HOSTILE: {"title": "Hostile targeted", "controls": [&"fire", &"target", &"subsystem"]},
	Moment.DOCKING: {"title": "Docking", "controls": [&"dock"]},
	Moment.GATE: {"title": "Jump gate", "controls": [&"jump"]},
	Moment.HYPERSPACE: {"title": "Hyperspace", "text": &"hyperspace", "words": ["Follow the beam to the next beacon.",
			"Speed is not shown here.", "Don't touch the sides of a vortex."], "controls": [&"turn", &"forward", &"back"]},
}


## The moment [param me] is in, in [param galaxy].
static func moment_of(me: Character, galaxy: Galaxy) -> Moment:
	if me == null or me.current_ship == null:
		return Moment.NONE
	var ship := me.current_ship
	if ForwardMarker.flown_by(me) == null:
		var console := me.current_console
		if galaxy.hud.passenger or (console and console.get_capability(HangarCapability)):
			return Moment.READY_ROOM
		# At work at another console: they know the list.
		return Moment.ABOARD if console == null and ship.ready_room() else Moment.NONE
	if ship.is_docked():
		return Moment.NONE
	var system := ship.get_current_system()
	if system and system == galaxy.zones.hyperspace():
		return Moment.HYPERSPACE
	var target := galaxy.hud.targets.target()
	if target == null:
		return Moment.FLYING
	var arena := system.arena if system else false
	if Hostility.hostile_to(me, target, arena):
		return Moment.HOSTILE if me.current_console.get_capability(WeaponsCapability) else Moment.FLYING
	for option in CommsMenu.options_for(me, target):
		if option.action == "request_docking":
			return Moment.DOCKING
		if option.action == "request_jump":
			return Moment.GATE
	return Moment.FLYING


## The actions that do [param control] on [param device] (InputHints).
static func actions_of(control: StringName, device: int) -> Array:
	var entry: Dictionary = CONTROLS[control]
	return entry.keys if device == InputHints.KEYBOARD else entry.get("pad", entry.keys)


## What to show at [param moment]: {title, words, rows: [{control, keys, what}]}, without
## what [param progress] says the player knows; {} for nothing. A control the pad has no
## button for shows its key.
static func content(moment: Moment, progress: HelpProgress, device: int, layout: StringName) -> Dictionary:
	var topic: Dictionary = TOPICS.get(moment, {})
	if topic.is_empty():
		return {}
	var words: Array = topic.words if topic.has("text") and not progress.knows(topic.text) else []
	var rows: Array[Dictionary] = []
	for control: StringName in topic.controls:
		if progress.knows(control) or rows.size() == MAX_ROWS:
			continue
		var keys := InputHints.texts(actions_of(control, device), device, layout)
		if keys.is_empty():
			keys = InputHints.texts(actions_of(control, InputHints.KEYBOARD), InputHints.KEYBOARD)
		if not keys.is_empty():
			rows.append({"control": control, "keys": keys, "what": CONTROLS[control].what})
	return {} if words.is_empty() and rows.is_empty() else {"title": topic.title, "words": words, "rows": rows}
