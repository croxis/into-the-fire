@tool
extends BTAction
## Travel: flies into an open vortex by its mouth (AiPilot.thread_vortex: lined
## up on its axis, clear of the walls): the origin gate's (travel_gate_id), or
## with [member exit] the exit to the destination in hyperspace (the yellow
## entry at its beacon, NpcTravel.exit_vortex). SUCCESS once the ship's entry
## ride has started (the vortex has it: RideIn then waits). While a vortex it is
## going into collapses (closed unused after 30 s, or its gate destroyed) it
## stays RUNNING, so the pilot brakes clear of it (thread_vortex waits outside
## a vortex not open); FAILURE once it has gone, or when it was never open, or
## the order changed: the leg starts again. Left any other way (the order
## cancelled, say), the pilot stops threading and holds rather than fly on in.

## Which vortex: the exit to the destination, in hyperspace (true), or the
## origin system's gate's (false).
@export var exit := false


func _generate_name() -> String:
	return "EnterExitVortex" if exit else "EnterVortex"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	if ship and ship.entry_ride:
		return SUCCESS
	if ship == null:
		return FAILURE
	var point: SpaceObject = null
	var open: Variant = null
	var maker := ""
	if exit:
		var galaxy := Galaxy.find_for(character)
		point = NpcTravel.exit_vortex(galaxy, blackboard.get_var(&"travel_destination", "", false))
		open = NpcTravel.point_open(point, NetworkTime.tick)
		maker = "the exit"
	else:
		# The gate FlyToGateApproach picked for this order; another order picks again.
		if blackboard.get_var(&"travel_gate_for", 0, false) != blackboard.get_var(&"travel_objective_id", 0, false):
			return FAILURE
		var gate := NpcTravel.gate_by_id(ship, blackboard.get_var(&"travel_gate_id", 0, false))
		if gate == null:
			return FAILURE
		point = (gate.get_component(JumpDrive) as JumpDrive).jump_point()
		open = NpcTravel.vortex_open(gate, NetworkTime.tick)
		maker = gate.name + "'s vortex"
	if open != true:
		var collapsing := point != null and character.ai_pilot.threading() == point
		return RUNNING if collapsing else FAILURE
	if character.ai_pilot.threading() != point:
		character.ai_pilot.thread_vortex(point)
		Log.log([character.name, " going into ", maker], Log.MessageType.INFO)
	return RUNNING


func _exit() -> void:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	if ship and not ship.entry_ride:
		character.ai_pilot.stop_threading(ship)
