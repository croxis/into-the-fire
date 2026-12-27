@tool
extends CharacterCondition
## Crew, a CARGO_RUN: its step is [member step], and this is the station for it.

@export var step := CargoRun.Step.BUY


func _generate_name() -> String:
	return "IsAtStation (%s)" % CargoRun.Step.keys()[step]


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	return SUCCESS if int(run.params.step) == step and CargoRun.next_station(galaxy, run) == get_ship() else FAILURE
