@tool
extends BTCondition
## Reinforce: succeeds while the pilot holds a REINFORCE claim, and puts what
## the travel tree reads on the blackboard as plain data (a jump makes a new
## character): the order's id, the system to help, and no gate picked (the nearest).


func _generate_name() -> String:
	return "HasReinforceOrder"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var order := CommanderReinforce.order_for(character, galaxy)
	if order == null:
		return FAILURE
	blackboard.set_var(&"travel_objective_id", order.id)
	blackboard.set_var(&"travel_destination", String(order.params.get("system", "")))
	blackboard.set_var(&"travel_via_gate_id", 0)
	return SUCCESS
