@tool
extends BTCondition
## Pilot, a CARGO_RUN: succeeds while its next station is in another system
## (CargoRun.system_to_reach), and puts what the travel tree reads on the
## blackboard as plain data (a jump makes a new character): the order's ID, that
## system, and no gate picked (the nearest).


func _generate_name() -> String:
	return "CargoRunElsewhere"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var run := CargoRun.held_by(character, galaxy) if galaxy else null
	var there := CargoRun.system_to_reach(galaxy, run, character.current_ship) \
			if run and character.current_ship else null
	if there == null:
		return FAILURE
	blackboard.set_var(&"travel_objective_id", run.id)
	blackboard.set_var(&"travel_destination", String(there.name))
	blackboard.set_var(&"travel_via_gate_id", 0)
	return SUCCESS
