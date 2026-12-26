@tool
extends CharacterAction
## Pilot, an ESCORT: home, to its own carrier. With [member everyone] the order
## is over and all its pilots go (EscortDuty.finish); else only this one, too
## damaged to go on, and nobody takes its place (EscortDuty.drop).

@export var everyone := false


func _generate_name() -> String:
	return "SendEscortHome" if everyone else "LeaveEscort"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	var order := EscortDuty.held_by(character, galaxy)
	if order == null:
		return FAILURE
	if everyone:
		EscortDuty.finish(galaxy, order)
	else:
		EscortDuty.drop(galaxy, order, character.pilot_id)
	return SUCCESS
