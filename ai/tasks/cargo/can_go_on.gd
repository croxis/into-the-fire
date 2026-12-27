@tool
extends CharacterCondition
## Crew, a CARGO_RUN: its next station is there and in reach (CargoRun.can_go_on).


func _generate_name() -> String:
	return "CanGoOn"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	return SUCCESS if CargoRun.can_go_on(galaxy, run, get_ship()) else FAILURE
