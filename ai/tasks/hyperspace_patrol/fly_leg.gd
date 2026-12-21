@tool
extends BTAction
## Hyperspace patrol, in hyperspace: follows the beam to the leg CircuitFinished
## picked (AiPilot.follow_beam, stopping at the point), once per leg. Running
## until the dynamic selector above hands over to going home.


func _generate_name() -> String:
	return "FlyLeg"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var legs: Array = blackboard.get_var(&"patrol_legs", [], false)
	var next: int = blackboard.get_var(&"patrol_leg", 0, false)
	if character == null or next >= legs.size():
		return FAILURE
	var point: Vector3 = legs[next]
	if not character.ai_pilot.following_beam_to(point):
		character.ai_pilot.follow_beam(point, 0.0)
		var prev: int = blackboard.get_var(&"patrol_prev_leg", 0, false)
		if next != prev or prev == 0:
			Log.log([character.name, " patrolling hyperspace: leg ", next + 1, " of ", legs.size()],
					Log.MessageType.INFO)
	return RUNNING


func _exit() -> void:
	var character := CommanderPatrol.character_of(agent)
	if character == null or not character.ai_pilot.following_beam():
		return
	# Sent home (the claim let go): the travel tree takes it from here. Else
	# interrupted (a fight): stop.
	if HyperspacePatrol.order_for(character, Galaxy.find_for(character)) != null:
		character.ai_pilot.halt()
