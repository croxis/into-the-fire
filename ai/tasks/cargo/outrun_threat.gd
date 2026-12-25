@tool
extends BTAction
## Pilot, a CARGO_RUN, running in hyperspace (CargoAlarm): flies on past the gate at full
## speed, never braking. RUNNING until it no longer runs, then FAILURE: the travel tree
## brings it back to the beam. In a star system FAILURE: it flies to its refuge like to
## any station.

var _flies := false  # Whether it has told the pilot to fly on.


func _generate_name() -> String:
	return "OutrunThreat"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var run := CargoRun.held_by(character, galaxy) if galaxy else null
	if run == null or not CargoAlarm.is_running(run) or int(run.params.refuge_id) != 0 \
			or character.current_ship == null:
		return FAILURE
	# Told once more when the travel tree's FollowBeam, left as this began, halted it.
	var pilot := character.ai_pilot
	if not pilot.following_beam() or pilot.beam_way(character.current_ship).dot(run.params.run_way) < 0.99:
		pilot.follow_beam(character.current_ship.global_position + run.params.run_way * CargoAlarm.FAR, 0.0)
	_flies = true
	return RUNNING


## Not running any more, or its order is over: nothing else slows a ship in hyperspace.
## Only after it flew: LimboAI calls this for a FAILURE too, so it came by every tick and
## halted the travel tree's flight.
func _exit() -> void:
	if not _flies:
		return
	_flies = false
	var character := CommanderPatrol.character_of(agent)
	if character and character.ai_pilot.following_beam():
		character.ai_pilot.halt()
