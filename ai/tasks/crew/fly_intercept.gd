@tool
extends CharacterAction
## Pilot: flies to the claimed INTERCEPT's last known position and holds there
## (no firing: the fight tree does that). RUNNING while it holds the order; the
## AI pilot is sent again only for another order or a new sighting; between them
## the point goes with its body.
## FAILURE when it is not in the contact's system.

var _objective_id := 0  # Kept across entries (a fight leaves and re-enters): the pilot keeps its way.
var _flying_to := []  # [body, position from it].


func _generate_name() -> String:
	return "FlyIntercept"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	var objective := CrewOrders.held_claim(character, galaxy) if galaxy else null
	if objective == null:
		return FAILURE
	var at: Variant = CrewOrders.intercept_point(character, objective)
	if at == null:
		return FAILURE
	var body := StringName(objective.params.get("body", &""))
	var sighting := [body, objective.params.get("position", Vector3.ZERO)]
	if _objective_id != objective.id or _flying_to != sighting or not character.ai_pilot.has_orders():
		character.ai_pilot.fly_to_beside(System.find_for(character.current_ship), body, sighting[1])
		_objective_id = objective.id
		_flying_to = sighting
		Log.log([character.name, " intercepting at ", at], Log.MessageType.INFO)
	return RUNNING
