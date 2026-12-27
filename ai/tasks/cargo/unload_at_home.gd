@tool
extends CharacterAction
## Crew, a CARGO_RUN back home: puts what is left in store and ends it, in one call
## (CargoRun.unload_at_home).


func _generate_name() -> String:
	return "UnloadAtHome"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	CargoRun.unload_at_home(get_character(), galaxy, run)
	return SUCCESS
