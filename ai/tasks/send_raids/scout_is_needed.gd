@tool
extends CharacterCondition
## Commander of a raiding carrier: it has no scout out, and may send one
## (CommanderRaid.scout_is_needed).


func _generate_name() -> String:
	return "ScoutIsNeeded"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderRaid.scout_is_needed(get_galaxy(), get_ship()) else FAILURE
