@tool
extends CharacterAction
## Travel, at a gate or a beacon's exit: RUNNING until the ship's escorts are with it
## (EscortDuty.is_missing_escorts), for EscortDuty.CHARGE_WAIT_TICKS at most (a minute;
## owner, 2026-12-23), then SUCCESS. At once for a ship without any. It goes on holding
## where it was sent meanwhile. Looked at twice a second.

const LOOK_TICKS := 30

var _since := -1


func _generate_name() -> String:
	return "GatherEscorts"


func _enter() -> void:
	_since = NetworkTime.tick
	looked_at = -1


func _tick(_delta: float) -> Status:
	var first := looked_at < 0
	if not look_due(LOOK_TICKS):
		return RUNNING
	var character := get_character()
	var ship := get_ship()
	var galaxy := get_galaxy()
	if ship == null or galaxy == null:
		return FAILURE
	if not EscortDuty.is_missing_escorts(galaxy, ship):
		return SUCCESS
	if NetworkTime.tick - _since >= EscortDuty.CHARGE_WAIT_TICKS:
		Log.log([character.name, " goes on, its escorts are late"], Log.MessageType.INFO)
		return SUCCESS
	if first:
		Log.log([character.name, " waits for its escorts before the vortex"], Log.MessageType.INFO)
	return RUNNING
