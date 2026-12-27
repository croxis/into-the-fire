@tool
extends CharacterAction
## Crew, a CARGO_RUN: its shuttle is in the hangar here; at home it picks one if it has none
## (CargoRun.find_shuttle). FAILURE with none.


func _generate_name() -> String:
	return "FindShuttle"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	return SUCCESS if CargoRun.find_shuttle(get_character(), galaxy, run) else FAILURE
