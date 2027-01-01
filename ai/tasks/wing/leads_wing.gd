@tool
extends CharacterCondition
## Pilot: an NPC who leads a wing on a mission (WingLeader.wing_of).


func _generate_name() -> String:
	return "LeadsWing"


func _tick(_delta: float) -> Status:
	return SUCCESS if WingLeader.wing_of(get_character(), get_galaxy()) else FAILURE
