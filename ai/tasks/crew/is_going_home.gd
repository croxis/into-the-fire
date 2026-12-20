@tool
extends BTCondition
## Pilot, fight tree: it holds a DOCK order (Engagement.going_home): a recall brings it home.
## Inverted in the tree.


func _generate_name() -> String:
	return "IsGoingHome"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	if character == null or character.current_ship == null:
		return FAILURE
	var galaxy := Galaxy.find_for(character)
	return SUCCESS if galaxy and Engagement.going_home(character, galaxy) else FAILURE
