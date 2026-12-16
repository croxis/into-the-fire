extends BTCondition
## Hyperspace patrol: succeeds when the pilot holds a HYPERSPACE_PATROL claim
## (HyperspacePatrol.order_for), and puts what the travel tasks it shares read
## on the blackboard: the order's id, home as the destination (out of home is
## the origin leg; in hyperspace, the circuit), and no gate picked (the nearest).


func _generate_name() -> String:
	return "HasHyperspacePatrol"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var order := HyperspacePatrol.order_for(character, galaxy)
	if order == null:
		return FAILURE
	blackboard.set_var(&"travel_objective_id", order.id)
	blackboard.set_var(&"travel_destination", String(order.params.get("system", "")))
	blackboard.set_var(&"travel_via_gate_id", 0)
	return SUCCESS
