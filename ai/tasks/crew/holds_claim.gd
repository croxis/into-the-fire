@tool
extends BTCondition
## Crew: the character has claimed an objective (it keeps it).


func _generate_name() -> String:
	return "HoldsClaim"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	if galaxy == null:
		return FAILURE
	return SUCCESS if CrewOrders.held_claim(character, galaxy) else FAILURE
