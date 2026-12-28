class_name FirstSteps
extends RefCounted
## Client: a new player's first-flight checklist (#99; owner, 2026-12-28), one per kind of
## start (Faction.first_steps). It ticks itself off from what the player does, one step at a
## time, and only guides: nothing waits for it and it pays nothing. HelpPanel shows it;
## HelpProgress remembers it on this computer.

## Each list's steps: ID (what _is_done looks for) and words.
const LISTS := {
	&"patrol": [[&"launch", "Launch a fighter"], [&"patrol", "Accept a patrol, at the top right"],
			[&"waypoint", "Fly to its marker"], [&"dock", "Dock again"]],
	&"trade": [[&"buy", "Buy goods at the Trade console"], [&"launch_loaded", "Launch the shuttle you loaded"],
			[&"dock_elsewhere", "Dock at another station"], [&"sell", "Sell them at its Trade console"]],
	&"raid": [[&"launch", "Launch a ship"], [&"target", "Target another ship"],
			[&"dock", "Dock at your carrier or base"]],
}

var _progress: HelpProgress
var _list := &""
var _flew := false  # Out in a small craft since they were last aboard something.
var _left := 0  # The ship ID of what they were last aboard.
var _cleared_for := 0  # Out: the ship ID of what they are cleared to dock at.


func _init(progress: HelpProgress) -> void:
	_progress = progress


## The list of [param me]'s start, or &"".
static func list_of(me: Character) -> StringName:
	var list: StringName = me.faction.first_steps if me and me.faction else &""
	return list if LISTS.has(list) else &""


## Ticks off what [param me] has done, looking at where they are now.
func look(me: Character) -> void:
	_list = list_of(me)
	if _list == &"" or me.current_ship == null:
		return
	var ship := me.current_ship
	var base := ship if ship.is_capital or ship.is_station else null
	if ship.is_docked():
		base = ship.docking.station()
	var out := base == null and ForwardMarker.flown_by(me) != null
	while _is_done(_current(), me, base, out):
		_progress.step_done(_list)
	if base:
		_flew = false
		_left = base.ship_id
		_cleared_for = 0
	elif out:
		_flew = true
		var status := ship.comms.dock_status
		_cleared_for = status.get("carrier", 0) if status.get("state") == "cleared" else 0


## The player left the world: where they were there says nothing about the next.
func forget_world() -> void:
	_flew = false
	_left = 0
	_cleared_for = 0


## Whether they flew to [param base] and docked. Shot down, they are back aboard one as the
## same pilot, so it must be the one they were cleared for: nobody docks without.
func _docked(me: Character, base: Ship) -> bool:
	return base != null and (me.current_ship.is_docked() or (_flew and base.ship_id == _cleared_for))


## The player bought or sold something (TradeScreen.traded).
func traded(selling: bool) -> void:
	if _list != &"" and _current() == (&"sell" if selling else &"buy"):
		_progress.step_done(_list)


## [{text, done}] for [param list].
func rows(list: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for step: Array in LISTS.get(list, []):
		out.append({"text": step[1], "done": out.size() < _progress.steps_done(list)})
	return out


func is_finished(list: StringName) -> bool:
	return _progress.steps_done(list) >= LISTS.get(list, []).size()


## The step to do next, or &"" when all are done.
func _current() -> StringName:
	return &"" if is_finished(_list) else LISTS[_list][_progress.steps_done(_list)][0]


func _is_done(step: StringName, me: Character, base: Ship, out: bool) -> bool:
	var galaxy := Galaxy.find_for(me)
	match step:
		&"launch":
			return out
		&"launch_loaded":  # Launch alone takes the oldest ship there, often a fighter.
			return out and not galaxy.purse.cargo.is_empty()
		&"patrol":
			return galaxy.state.objectives.claimed_by(me.pilot_id).any(func(o: Objective) -> bool:
					return o.type == Objective.Type.PATROL)
		&"waypoint":
			return galaxy.purse.patrol.get("hits", 0) > 0
		&"target":
			return out and galaxy.hud.targets.target() != null
		&"dock":
			return _docked(me, base)
		&"dock_elsewhere":
			return _docked(me, base) and base.ship_id != _left
	return false
