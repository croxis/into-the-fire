@tool
extends BTCondition
## Pilot, a RAID or SCOUT: it is over (RaidDuty.is_over), or this pilot is out of it
## (turned_back). Looked at twice a second.

const LOOK_TICKS := 30

var _looked_at := -1


func _generate_name() -> String:
	return "RaidIsOver"


func _tick(_delta: float) -> Status:
	var now := NetworkTime.tick
	if _looked_at >= 0 and now >= _looked_at and now - _looked_at < LOOK_TICKS:
		return FAILURE
	_looked_at = now
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var order := RaidDuty.held_or_scouting(character, galaxy)
	if order:
		RaidDuty.note_seen(galaxy, order)
	return SUCCESS if order and (RaidDuty.is_over(galaxy, order) \
			or RaidDuty.turned_back(order, character.pilot_id)) else FAILURE
