@tool
extends BTCondition
## Hyperspace patrol: succeeds when there is no circuit left to fly (its beacon
## or beams have gone) or the last leg is flown; otherwise fails, having put
## the circuit (`patrol_legs`) and the leg to fly (`patrol_leg`) on the
## blackboard for FlyLeg. The leg number is plain data kept per order
## (`patrol_leg_for`), so a fight in between resumes the circuit.


func _generate_name() -> String:
	return "CircuitFinished"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	var galaxy := Galaxy.find_for(character) if character else null
	if ship == null or galaxy == null:
		return FAILURE
	var order_id: int = blackboard.get_var(&"travel_objective_id", 0, false)
	if galaxy.state.objectives.get_objective(order_id) == null:
		return FAILURE
	var home: String = blackboard.get_var(&"travel_destination", "", false)
	var legs := HyperspacePatrol.circuit(galaxy, home)
	if legs.is_empty():
		return SUCCESS  # Its beacon or beams have gone: nothing to patrol, home by the exit.
	var leg: int = blackboard.get_var(&"patrol_leg", 0, false)
	if blackboard.get_var(&"patrol_leg_for", 0, false) != order_id:
		leg = 0
	var next := HyperspacePatrol.leg_after(leg, ship.global_position, legs)
	blackboard.set_var(&"patrol_leg_for", order_id)
	blackboard.set_var(&"patrol_prev_leg", leg)
	blackboard.set_var(&"patrol_leg", next)
	blackboard.set_var(&"patrol_legs", legs)
	if next >= legs.size():
		blackboard.set_var(&"patrol_leg_for", 0)  # Launched again for it later: from the start.
		return SUCCESS
	return FAILURE
