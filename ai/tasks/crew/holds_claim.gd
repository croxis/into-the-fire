@tool
extends CharacterCondition
## Crew: the character has claimed an objective (it keeps it).


func _generate_name() -> String:
	return "HoldsClaim"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	if galaxy == null:
		return FAILURE
	return SUCCESS if CrewOrders.held_claim(character, galaxy) else FAILURE
