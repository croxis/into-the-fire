@tool
extends CharacterAction
## Crew: claims the best scored open posting for its faction that it can carry
## out (CrewOrders.claim_posted). Fails when there is none.


func _generate_name() -> String:
	return "ClaimBestPosted"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	if galaxy == null:
		return FAILURE
	return SUCCESS if CrewOrders.claim_posted(character, galaxy) else FAILURE
