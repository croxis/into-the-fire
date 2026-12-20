@tool
extends BTAction
## Pilot: flies the claimed PATROL's route round its anchor ship, looping.
## RUNNING while it holds the order; the AI pilot is sent only for another
## order or once it has no orders, so a fight in between doesn't restart the
## route. FAILURE when the anchor or route is gone.

var _objective_id := 0  # Kept across entries (a fight leaves and re-enters).


func _generate_name() -> String:
	return "FlyPatrolRoute"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var objective := CrewOrders.held_claim(character, galaxy) if galaxy else null
	if objective == null:
		return FAILURE
	if _objective_id != objective.id or not character.ai_pilot.has_orders():
		var patrol := CrewOrders.patrol_of(galaxy, objective)
		if patrol.is_empty():
			return FAILURE
		character.ai_pilot.follow(patrol["route"], true, patrol["anchor"])
		_objective_id = objective.id
		Log.log([character.name, " flying ", objective, " round ", patrol["anchor"].name], Log.MessageType.INFO)
	return RUNNING
