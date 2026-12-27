@tool
extends CharacterAction
## Crew, a CARGO_RUN: with its home gone, it turns back (CargoRun.turn_back_without_home). Always SUCCESS:
## the tasks after it find where it ends.


func _generate_name() -> String:
	return "TurnBackWithoutHome"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	CargoRun.turn_back_without_home(galaxy, run)
	return SUCCESS
