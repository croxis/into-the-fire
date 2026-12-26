@tool
extends CharacterCondition
## Pilot, an ESCORT: its charge is home, or gone (EscortDuty.is_over). Looked at twice
## a second: with the charge docked, it goes through the system's hangars.

const LOOK_TICKS := 30


func _generate_name() -> String:
	return "EscortIsOver"


func _tick(_delta: float) -> Status:
	if not look_due(LOOK_TICKS):
		return FAILURE
	var character := get_character()
	var galaxy := get_galaxy()
	var order := EscortDuty.held_by(character, galaxy)
	return SUCCESS if order and EscortDuty.is_over(galaxy, order) else FAILURE
