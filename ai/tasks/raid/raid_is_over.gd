@tool
extends CharacterCondition
## Pilot, a RAID or SCOUT: it is over (RaidDuty.is_over), or this pilot is out of it
## (turned_back). Looked at twice a second.

const LOOK_TICKS := 30


func _generate_name() -> String:
	return "RaidIsOver"


func _tick(_delta: float) -> Status:
	if not look_due(LOOK_TICKS):
		return FAILURE
	var character := get_character()
	var galaxy := get_galaxy()
	var order := RaidDuty.held_or_scouting(character, galaxy)
	if order:
		RaidDuty.note_seen(galaxy, order)
	return SUCCESS if order and (RaidDuty.is_over(galaxy, order) \
			or RaidDuty.turned_back(order, character.pilot_id)) else FAILURE
