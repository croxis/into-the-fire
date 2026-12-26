@tool
extends CharacterCondition
## Commander of a raiding carrier: it hides.


func _generate_name() -> String:
	return "IsHiding"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderProwl.order_of(get_galaxy(), get_ship()).params.hiding else FAILURE
