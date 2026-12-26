@tool
extends CharacterCondition
## Pilot, fight tree: it holds a DOCK order (Engagement.going_home): a recall brings it home.
## Inverted in the tree.


func _generate_name() -> String:
	return "IsGoingHome"


func _tick(_delta: float) -> Status:
	var character := get_character()
	if character == null or character.current_ship == null:
		return FAILURE
	var galaxy := get_galaxy()
	return SUCCESS if galaxy and Engagement.going_home(character, galaxy) else FAILURE
