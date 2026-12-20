@tool
extends BTCondition
## Pilot, fight tree: its faction (or its parent's) has a doctrine: without one it engages nothing
## on its own.


func _generate_name() -> String:
	return "HasDoctrine"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	if character == null or character.current_ship == null:
		return FAILURE
	var doctrine := character.faction.get_doctrine() if character.faction else null
	return SUCCESS if doctrine else FAILURE
