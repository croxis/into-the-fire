@tool
extends BTAction
## Crew: claims the best scored open posting for its faction that it can carry
## out (CrewOrders.claim_posted). Fails when there is none.


func _generate_name() -> String:
	return "ClaimBestPosted"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	if galaxy == null:
		return FAILURE
	return SUCCESS if CrewOrders.claim_posted(character, galaxy) else FAILURE
