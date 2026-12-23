@tool
extends BTAction
## Crew, aboard with a CARGO_RUN: loads, unloads, buys or sells here, or ends the
## run (CargoRun.work_aboard). SUCCESS when it did, FAILURE when there is
## nothing to do here (it launches next) or it holds no run.


func _generate_name() -> String:
	return "WorkCargoRun"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var run := CargoRun.held_by(character, galaxy) if galaxy else null
	return SUCCESS if run and CargoRun.work_aboard(character, galaxy, run) else FAILURE
