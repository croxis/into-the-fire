@tool
extends CharacterCondition
## Commander of a raiding carrier: its side has a raid out, from any carrier. One at a time.


func _generate_name() -> String:
	return "RaidIsOut"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderRaid.order_of(get_galaxy(), get_ship().faction, Objective.Type.RAID) else FAILURE
