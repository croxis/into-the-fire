@tool
extends CharacterAction
## Crew, a CARGO_RUN where it buys: loads, and its step is SELL, in one call, so a save has both or
## neither (CargoRun.buy).


func _generate_name() -> String:
	return "BuyCargo"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	CargoRun.buy(galaxy, run, get_ship())
	return SUCCESS
