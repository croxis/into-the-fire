@tool
extends CharacterAction
## Crew: claims the best order given to this character outright that it can
## carry out (CrewOrders.claim_assigned). Fails when there is none.


func _generate_name() -> String:
	return "ClaimAssigned"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	if galaxy == null:
		return FAILURE
	return SUCCESS if CrewOrders.claim_assigned(character, galaxy) else FAILURE
