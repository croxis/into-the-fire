@tool
extends BTCondition
## Pilot, an ESCORT: its charge is home, or gone (EscortDuty.is_over). Looked at twice
## a second: with the charge docked, it goes through the system's hangars.

const LOOK_TICKS := 30

var _looked_at := -1


func _generate_name() -> String:
	return "EscortIsOver"


func _tick(_delta: float) -> Status:
	var now := NetworkTime.tick
	if _looked_at >= 0 and now >= _looked_at and now - _looked_at < LOOK_TICKS:
		return FAILURE
	_looked_at = now
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var order := EscortDuty.held_by(character, galaxy)
	return SUCCESS if order and EscortDuty.is_over(galaxy, order) else FAILURE
