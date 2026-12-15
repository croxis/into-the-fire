@tool
extends BTAction
## Travel, origin leg: RUNNING until the gate's vortex (travel_gate_id) is fully
## open (4.38 s after the request), then SUCCESS. FAILURE when the gate isn't
## opening at all (closed meanwhile): the leg starts again and asks again.


func _generate_name() -> String:
	return "AwaitVortex"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	var gate := NpcTravel.gate_by_id(ship, blackboard.get_var(&"travel_gate_id", 0, false)) if ship else null
	if gate == null:
		return FAILURE
	var open: Variant = NpcTravel.vortex_open(gate, NetworkTime.tick)
	if open == null:
		return FAILURE
	return SUCCESS if open else RUNNING
