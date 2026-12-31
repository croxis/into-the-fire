class_name HelpTopics
extends RefCounted
## What the help panel says at each moment (#99; owner, 2026-12-27): only the controls
## useful then, MAX_ROWS at most. HelpPanel draws it; InputHints names the keys.

enum Moment { NONE, ABOARD, READY_ROOM, FLYING, HOSTILE, DOCKING, GATE, HYPERSPACE, MARKET, PATROL_OVER, WAITING, CLEARED }

const MAX_ROWS := 5
## When the wing menu is shown first, to a player who may summon a wing or leads one.
const WING_MOMENTS: Array[Moment] = [Moment.READY_ROOM, Moment.MARKET, Moment.FLYING]

## Each control: what it does, and the actions a keyboard and a pad do it with.
## `radial` is where the radial menu has it, on a pad with a button for that: the direction
## and what it is called there (RadialMenu.picked).
## A pad's thrust actions are named the wrong way round: throttle_backward is the one
## that pushes the ship forward (PlayerInput reads them as an axis, and forward is -1).
const CONTROLS := {
	&"turn": {"what": "Turn", "keys": [&"rotate_down_full", &"rotate_left_full", &"rotate_up_full", &"rotate_right_full"],
			"pad": [&"up_rotation", &"left_rotation", &"down_rotation", &"right_rotation"]},
	&"forward": {"what": "Thrust forward", "keys": [&"forward_full_thrust"], "pad": [&"throttle_backward"]},
	&"back": {"what": "Thrust back", "keys": [&"backward_full_thrust"], "pad": [&"throttle_forward"]},
	&"autobreak": {"what": "Autobreak: stop for me", "keys": [&"autobreak_toggle"],
			"radial": ["down: autobreak", "autobreak"]},
	&"target": {"what": "Target the next ship", "keys": [&"target_next"]},
	&"fire": {"what": "Fire", "keys": [&"fire_primary"]},
	&"subsystem": {"what": "Aim at a part of it", "keys": [&"target_subsystem"],
			"radial": ["down right: aim at a part", "aim"]},
	&"dock": {"what": "Comms: request docking", "keys": [&"comms"],
			"radial": ["up: request docking", "request_docking"]},
	&"jump": {"what": "Comms: request jump", "keys": [&"comms"],
			"radial": ["up: request jump", "request_jump"]},
	&"trade": {"what": "Trade: load a ship kept here", "keys": [&"trade"]},
	&"map": {"what": "Map: set a course", "keys": [&"star_map"]},
	&"wing": {"what": "Wing: summon, give orders", "keys": [&"wing_menu"],
			"radial": ["", "wing"], "then": &"target_prev"},
}

## Each moment: its title, words (known as the hint `text`) and controls. Words without
## a `text`, and the controls of an `always` moment, show however often they were used.
const TOPICS := {
	Moment.ABOARD: {"title": "Go flying", "text": &"launch", "words": ["Take the ReadyRoom, in the list", "at the top left."], "controls": []},
	Moment.READY_ROOM: {"title": "Go flying", "text": &"launch", "words": ["Click Launch."], "controls": []},
	Moment.MARKET: {"title": "Ready room", "text": &"launch", "words": ["Click Launch to go flying."], "controls": [&"trade"]},
	Moment.FLYING: {"title": "Flying", "controls": [&"turn", &"forward", &"back", &"autobreak", &"target"]},
	Moment.HOSTILE: {"title": "Hostile targeted", "controls": [&"fire", &"target", &"subsystem"]},
	Moment.DOCKING: {"title": "Docking", "controls": [&"dock"]},
	Moment.PATROL_OVER: {"title": "Patrol over: dock", "always": true, "words": ["Target your carrier or base, then ask",
			"it by comms to let you dock."], "controls": [&"target", &"dock"]},
	Moment.WAITING: {"title": "Waiting to dock", "words": ["Wait for a free bay."], "controls": []},
	Moment.CLEARED: {"title": "Cleared to dock", "always": true, "words": ["Fly slowly into the bay marked",
			"on your screen."], "controls": [&"autobreak"]},
	Moment.GATE: {"title": "Jump gate", "controls": [&"jump"]},
	Moment.HYPERSPACE: {"title": "Hyperspace", "text": &"hyperspace", "words": ["Near a beacon, move until the next one is inside its purple ring: that is the beam.", "Follow the beam to the next beacon. With no beam, beacon or ship in range, your ship is lost in a minute.",
			"Away from beacons there is no autobreak, and no speed shown.", "Don't touch the sides of a vortex."], "controls": [&"map", &"turn", &"forward", &"back", &"autobreak"]},
}


## The moment [param me] is in, in [param galaxy].
static func moment_of(me: Character, galaxy: Galaxy) -> Moment:
	if me == null or me.current_ship == null:
		return Moment.NONE
	var ship := me.current_ship
	if ForwardMarker.flown_by(me) == null:
		var console := me.current_console
		if galaxy.hud.passenger or (console and console.get_capability(HangarCapability)):
			var market := Market.aboard(me)
			var trades := TradeScreen.console_of(ship) != null and market != null and not market.goods().is_empty()
			return Moment.MARKET if trades else Moment.READY_ROOM
		# At work at another console: they know the list.
		return Moment.ABOARD if console == null and ship.ready_room() else Moment.NONE
	if ship.is_docked():
		return Moment.NONE
	var system := ship.get_current_system()
	if system and system == galaxy.zones.hyperspace():
		return Moment.HYPERSPACE
	# Their patrol is over (PatrolShifts.must_dock): how to get home, in place of the flying help.
	var home := Moment.FLYING
	if galaxy.purse.must_dock:
		home = _way_home(ship, galaxy)
	var target := galaxy.hud.targets.target()
	if target == null:
		return home
	var arena := system.arena if system else false
	if Hostility.hostile_to(me, target, arena) or Hostility.threatens(target, me, arena):
		return Moment.HOSTILE if me.current_console.get_capability(WeaponsCapability) else home
	for option in CommsMenu.options_for(me, target):
		if option.action == "request_docking":
			return Moment.DOCKING if home == Moment.FLYING else home
		if option.action == "request_jump":
			return Moment.GATE
	return home


## Where [param ship] is in getting a bay to dock at. A carrier that is gone never takes
## its answer back, so one this client doesn't know counts as never asked.
static func _way_home(ship: Ship, galaxy: Galaxy) -> Moment:
	var status: Dictionary = ship.comms.dock_status
	if DockStatusLabel.find_carrier(galaxy, status):
		match status.get("state", ""):
			"waiting":
				return Moment.WAITING
			"cleared":
				return Moment.CLEARED
	return Moment.PATROL_OVER


## The actions that do [param control] on [param device] (InputHints).
static func actions_of(control: StringName, device: int) -> Array:
	var entry: Dictionary = CONTROLS[control]
	return entry.keys if device == InputHints.KEYBOARD else entry.get("pad", entry.keys)


## What to show at [param moment]: {title, words, rows: [{control, keys, what, actions}]}, without
## what [param progress] says the player knows; {} for nothing. A control the pad has no
## button for is in the radial menu, else shows its key. `actions` are what a press of
## those keys is (none for the radial menu: opening it is not yet using it).
static func content(moment: Moment, progress: HelpProgress, device: int, layout: StringName,
		wing := false) -> Dictionary:
	var topic: Dictionary = TOPICS.get(moment, {})
	if topic.is_empty():
		return {}
	var words: Array = topic.get("words", [])
	if topic.has("text") and progress.knows(topic.text):
		words = []
	var rows: Array[Dictionary] = []
	var controls: Array = topic.controls
	if wing and moment in WING_MOMENTS:
		controls = [&"wing"] + controls
	for control: StringName in controls:
		if (progress.knows(control) and not topic.get("always", false)) or rows.size() == MAX_ROWS:
			continue
		var entry: Dictionary = CONTROLS[control]
		var what: String = entry.what
		var actions := actions_of(control, device)
		var keys := InputHints.texts(actions, device, layout)
		if keys.is_empty() and entry.has("radial"):
			actions = []
			keys = InputHints.texts([&"radial_menu"], device, layout)
			what = "Hold, point %s" % entry.radial[0]
			if entry.has("then"):
				var then := InputHints.texts([entry.then], device, layout)
				what = "Hold, then %s: wing orders" % then[0] if not then.is_empty() else ""
			if what == "":
				keys = []
		if keys.is_empty():
			actions = actions_of(control, InputHints.KEYBOARD)
			keys = InputHints.texts(actions, InputHints.KEYBOARD)
			what = entry.what
		if not keys.is_empty():
			rows.append({"control": control, "keys": keys, "what": what, "actions": actions})
	return {} if words.is_empty() and rows.is_empty() else {"title": topic.title, "words": words, "rows": rows}
