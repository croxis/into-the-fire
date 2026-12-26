@tool
extends CharacterCondition
## Commander of a raiding carrier: no cargo ship has come for long, and no raid is out
## (CommanderProwl.trade_is_quiet).


func _generate_name() -> String:
	return "TradeIsQuiet"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderProwl.trade_is_quiet(get_galaxy(), get_ship()) else FAILURE
