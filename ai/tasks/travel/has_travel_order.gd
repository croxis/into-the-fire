@tool
extends BTCondition
## Pilot: succeeds while this character has a TRAVEL order (claiming one
## assigned to it: NpcTravel.order_for), putting where it goes on the
## blackboard as plain data (it survives a jump; objects don't).


func _generate_name() -> String:
	return "HasTravelOrder"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var order := NpcTravel.order_for(character, galaxy) if galaxy else null
	if order == null:
		return FAILURE
	blackboard.set_var(&"travel_objective_id", order.id)
	blackboard.set_var(&"travel_destination", String(order.params.get("destination", "")))
	blackboard.set_var(&"travel_via_gate_id", int(order.params.get("via_gate_id", 0)))
	return SUCCESS
