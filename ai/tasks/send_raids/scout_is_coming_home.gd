@tool
extends CharacterCondition
## Commander of a raiding carrier: its scout was called home and is on its way.


func _generate_name() -> String:
	return "ScoutIsComingHome"


func _tick(_delta: float) -> Status:
	var scout := CommanderRaid.scout_of(get_galaxy(), get_ship())
	return SUCCESS if scout and scout.params.has("ended") else FAILURE
