@tool
extends CharacterCondition
## Commander of a raiding carrier: it is where it waits, not hiding, and first of the carriers there
## (CommanderRaid.is_its_turn).


func _generate_name() -> String:
	return "MaySendFighters"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderRaid.is_its_turn(get_galaxy(), get_ship()) else FAILURE
