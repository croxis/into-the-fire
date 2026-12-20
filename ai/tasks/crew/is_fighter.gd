@tool
extends BTCondition
## Pilot, fight tree: in a ship that is neither a station nor a capital ship, of a faction
## (Engagement.is_fighter).


func _generate_name() -> String:
	return "IsFighter"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	if character == null or character.current_ship == null:
		return FAILURE
	return SUCCESS if Engagement.is_fighter(character) else FAILURE
