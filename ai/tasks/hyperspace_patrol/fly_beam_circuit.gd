extends BTAction
## Hyperspace patrol, in hyperspace: flies the circuit (HyperspacePatrol.circuit)
## leg by leg on the beams (AiPilot.follow_beam, stopping at each point), then
## sends the pilot home (HyperspacePatrol.send_home: TRAVEL, then DOCK) and
## succeeds; also when there is no circuit (its beacon gone). Which leg it is on is kept on the blackboard (plain data, for the
## order it was started for), so a fight in between resumes the circuit.


func _generate_name() -> String:
	return "FlyBeamCircuit"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	var galaxy := Galaxy.find_for(character) if character else null
	if ship == null or galaxy == null:
		return FAILURE
	var order_id: int = blackboard.get_var(&"travel_objective_id", 0, false)
	var order := galaxy.state.objectives.get_objective(order_id)
	var home: String = blackboard.get_var(&"travel_destination", "", false)
	var legs := HyperspacePatrol.circuit(galaxy, home)
	if order == null:
		return FAILURE
	if legs.is_empty():
		# Its beacon or beams have gone: nothing to patrol, and the gate leg
		# can't run here. Home by the exit, as at the end.
		HyperspacePatrol.send_home(galaxy, order, character.pilot_id)
		return SUCCESS
	var leg: int = blackboard.get_var(&"patrol_leg", 0, false)
	if blackboard.get_var(&"patrol_leg_for", 0, false) != order_id:
		leg = 0
	var next := HyperspacePatrol.leg_after(leg, ship.global_position, legs)
	blackboard.set_var(&"patrol_leg_for", order_id)
	blackboard.set_var(&"patrol_leg", next)
	if next >= legs.size():
		blackboard.set_var(&"patrol_leg_for", 0)  # Launched again for it later: from the start.
		HyperspacePatrol.send_home(galaxy, order, character.pilot_id)
		return SUCCESS
	if not character.ai_pilot.following_beam_to(legs[next]):
		character.ai_pilot.follow_beam(legs[next], 0.0)
		if next != leg or leg == 0:
			Log.log([character.name, " patrolling hyperspace: leg ", next + 1, " of ", legs.size()],
					Log.MessageType.INFO)
	return RUNNING


func _exit() -> void:
	if get_status() == SUCCESS:
		return  # Sent home: the travel tree takes it from here.
	var character := CommanderPatrol.character_of(agent)
	if character and character.ai_pilot.following_beam():
		character.ai_pilot.halt()
