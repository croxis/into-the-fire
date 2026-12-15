@tool
extends BTAction
## Travel, origin leg: flies into the gate's open vortex (travel_gate_id) by its
## mouth (AiPilot.thread_vortex: lined up on its axis, clear of the walls).
## SUCCESS once the ship's entry ride has started (the vortex has it: RideIn
## then waits). While a vortex it is going into collapses (closed unused after
## 30 s, or its gate destroyed) it stays RUNNING, so the pilot brakes clear of
## it (thread_vortex waits outside a vortex not open); FAILURE once it has
## gone, or when it was never open, or the order changed: the leg starts again,
## back at the approach point. Left any other way (the order cancelled, say),
## the pilot stops threading and holds rather than fly on in.


func _generate_name() -> String:
	return "EnterVortex"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	if ship and ship.entry_ride:
		return SUCCESS
	# The gate FlyToGateApproach picked for this order; another order picks again.
	if blackboard.get_var(&"travel_gate_for", 0, false) != blackboard.get_var(&"travel_objective_id", 0, false):
		return FAILURE
	var gate := NpcTravel.gate_by_id(ship, blackboard.get_var(&"travel_gate_id", 0, false)) if ship else null
	if gate == null:
		return FAILURE
	var point := (gate.get_component(JumpDrive) as JumpDrive).jump_point()
	if NpcTravel.vortex_open(gate, NetworkTime.tick) != true:
		var collapsing := point != null and character.ai_pilot.threading() == point
		return RUNNING if collapsing else FAILURE
	if character.ai_pilot.threading() != point:
		character.ai_pilot.thread_vortex(point)
		Log.log([character.name, " going into ", gate.name, "'s vortex"], Log.MessageType.INFO)
	return RUNNING


func _exit() -> void:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	if ship and not ship.entry_ride:
		character.ai_pilot.stop_threading(ship)
