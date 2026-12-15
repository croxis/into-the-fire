@tool
extends BTAction
## Travel, origin leg: picks the gate to leave by (the order's via_gate_id,
## else the system's nearest; its ship_id goes on the blackboard as
## travel_gate_id) and flies to its approach point (NpcTravel.approach_point),
## moving with the gate. RUNNING until settled there, then SUCCESS; it keeps
## holding there afterwards. FAILURE when the system has no gate.

var _flying_to := 0  # The gate it sent the AI pilot to since it was entered.


func _generate_name() -> String:
	return "FlyToGateApproach"


func _enter() -> void:
	_flying_to = 0  # Entered again (after a fight, say): send the pilot again.


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	if ship == null:
		return FAILURE
	# The gate picked for this order; a new order (another via_gate_id) picks again.
	var order_id: int = blackboard.get_var(&"travel_objective_id", 0, false)
	var gate: SpaceObject = null
	if blackboard.get_var(&"travel_gate_for", 0, false) == order_id:
		gate = NpcTravel.gate_by_id(ship, blackboard.get_var(&"travel_gate_id", 0, false))
	if gate == null:
		gate = NpcTravel.gate_for(ship, blackboard.get_var(&"travel_via_gate_id", 0, false))
	if gate == null:
		blackboard.set_var(&"travel_gate_id", 0)
		return FAILURE
	blackboard.set_var(&"travel_gate_id", gate.ship_id)
	blackboard.set_var(&"travel_gate_for", order_id)
	if _flying_to != gate.ship_id or not character.ai_pilot.has_orders():
		NpcTravel.fly_to_approach(character, gate)
		_flying_to = gate.ship_id
	return SUCCESS if NpcTravel.settled(character, gate) else RUNNING
