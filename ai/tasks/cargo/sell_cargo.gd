@tool
extends CharacterAction
## Crew, a CARGO_RUN where it sells: sells or unloads, and its step is HOME, in one call, so a save
## has both or neither (CargoRun.sell).


func _generate_name() -> String:
	return "SellCargo"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	CargoRun.sell(galaxy, run, get_ship())
	return SUCCESS
