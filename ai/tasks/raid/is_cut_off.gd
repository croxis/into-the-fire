@tool
extends CharacterCondition
## Pilot, a RAID, in a star system: no gate to go home by, or its carrier gone and another here
## (RaidDuty.is_cut_off). It then leaves the raid, or no other could follow. Looked at twice a second.

const LOOK_TICKS := 30


func _generate_name() -> String:
	return "IsCutOff"


func _tick(_delta: float) -> Status:
	if not look_due(LOOK_TICKS):
		return FAILURE
	var character := get_character()
	var galaxy := get_galaxy()
	var order := RaidDuty.held_by(character, galaxy)
	return SUCCESS if order and RaidDuty.is_cut_off(character, galaxy, order) else FAILURE
