@tool
extends CharacterAction
## Travel: at its destination, the order is done (NpcTravel.complete).


func _generate_name() -> String:
	return "CompleteTravel"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	var order := galaxy.state.objectives.get_objective(blackboard.get_var(&"travel_objective_id", 0, false)) \
			if galaxy else null
	if order == null:
		return FAILURE
	NpcTravel.complete(character, galaxy, order)
	return SUCCESS
