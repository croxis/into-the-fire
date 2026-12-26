@tool
extends CharacterCondition
## Commander of a raiding carrier: it is still on its way to where it was sent.


func _generate_name() -> String:
	return "IsUnderWay"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderProwl.is_under_way(get_ship(), CommanderProwl.order_of(get_galaxy(), get_ship())) else FAILURE
