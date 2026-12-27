@tool
extends CharacterAction
## Crew, a CARGO_RUN without a shuttle: it is over, and they go home (CargoRun.give_up).


func _generate_name() -> String:
	return "GiveUpRun"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	CargoRun.give_up(get_character(), galaxy, run)
	return SUCCESS
