@tool
extends CharacterCondition
## Commander of a hidden carrier: too soon to come out (CommanderProwl.HIDE_TICKS).


func _generate_name() -> String:
	return "DangerIsRecent"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderProwl.danger_is_recent(CommanderProwl.order_of(get_galaxy(), get_ship())) else FAILURE
