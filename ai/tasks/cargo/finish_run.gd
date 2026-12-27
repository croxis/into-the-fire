@tool
extends CharacterAction
## Crew, a CARGO_RUN: it is over (CargoRun.finish).


func _generate_name() -> String:
	return "FinishRun"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	CargoRun.finish(galaxy, run)
	return SUCCESS
