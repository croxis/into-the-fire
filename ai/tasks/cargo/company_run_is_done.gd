@tool
extends CharacterCondition
## Crew, a trading company's CARGO_RUN: all sold, so it ends wherever it is (CargoRun.companys_is_done).


func _generate_name() -> String:
	return "CompanyRunIsDone"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	return SUCCESS if CargoRun.companys_is_done(get_ship(), run) else FAILURE
