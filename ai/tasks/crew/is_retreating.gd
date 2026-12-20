@tool
extends BTCondition
## Pilot, fight tree: its hull is below the doctrine's retreat line (Engagement.retreating):
## survival comes before orders. Inverted in the tree.


func _generate_name() -> String:
	return "IsRetreating"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	if character == null or character.current_ship == null:
		return FAILURE
	var doctrine := character.faction.get_doctrine() if character.faction else null
	return SUCCESS if doctrine and Engagement.retreating(character.current_ship, doctrine) else FAILURE
