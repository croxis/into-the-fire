@tool
extends BTAction
## Hyperspace patrol: sends the pilot home (HyperspacePatrol.send_home: the
## claim let go, TRAVEL out by the exit, then DOCK) and succeeds.


func _generate_name() -> String:
	return "SendPatrolHome"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	if galaxy == null:
		return FAILURE
	var order := galaxy.state.objectives.get_objective(blackboard.get_var(&"travel_objective_id", 0, false))
	if order == null:
		return FAILURE
	HyperspacePatrol.send_home(galaxy, order, character.pilot_id)
	return SUCCESS
