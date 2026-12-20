@tool
extends BTAction
## Pilot: flies to the claimed INTERCEPT's last known position and holds there
## (no firing: the fight tree does that). RUNNING while it holds the order; the
## AI pilot is sent again only for another order or when the position moves.
## FAILURE when it is not in the contact's system.

var _objective_id := 0  # Kept across entries (a fight leaves and re-enters): the pilot keeps its way.
var _flying_to := Vector3.INF


func _generate_name() -> String:
	return "FlyIntercept"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var objective := CrewOrders.held_claim(character, galaxy) if galaxy else null
	if objective == null:
		return FAILURE
	var at: Variant = CrewOrders.intercept_point(character, objective)
	if at == null:
		return FAILURE
	if _objective_id != objective.id or _flying_to != at or not character.ai_pilot.has_orders():
		character.ai_pilot.fly_to(at)
		_objective_id = objective.id
		_flying_to = at
		Log.log([character.name, " intercepting at ", at], Log.MessageType.INFO)
	return RUNNING
