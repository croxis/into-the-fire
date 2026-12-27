@tool
extends CharacterAction
## Crew, a CARGO_RUN that can't go on: home instead, or over (CargoRun.turn_back_or_strand).


func _generate_name() -> String:
	return "TurnBackOrStrand"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	CargoRun.turn_back_or_strand(galaxy, run)
	return SUCCESS
