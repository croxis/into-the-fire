@tool
extends CharacterCondition
## Crew, aboard: holds a CARGO_RUN. First in the tree of its work at a dock: the tasks after it count on it.


func _generate_name() -> String:
	return "HasCargoRun"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	return SUCCESS if galaxy and get_ship() and CargoRun.held_by(get_character(), galaxy) else FAILURE
