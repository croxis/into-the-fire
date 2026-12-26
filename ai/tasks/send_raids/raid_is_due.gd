@tool
extends CharacterCondition
## Commander of a raiding carrier: time for a raid, with pilots enough (CommanderRaid.raid_is_due).


func _generate_name() -> String:
	return "RaidIsDue"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderRaid.raid_is_due(get_galaxy(), get_ship()) else FAILURE
