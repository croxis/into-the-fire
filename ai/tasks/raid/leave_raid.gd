@tool
extends CharacterAction
## Pilot, a RAID or SCOUT: lets go of it and docks at its carrier (RaidDuty.leave). With
## [member everyone] it only marks the order as over, for all its pilots (RaidDuty.finish), if it is.

@export var everyone := false


func _generate_name() -> String:
	return "EndRaid" if everyone else "LeaveRaid"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	var order := RaidDuty.held_or_scouting(character, galaxy)
	if order == null:
		return FAILURE
	if everyone:
		if RaidDuty.is_over(galaxy, order):  # Not when only this pilot turned back.
			RaidDuty.finish(galaxy, order)
	else:
		RaidDuty.leave(galaxy, order, character.pilot_id)
	return SUCCESS
