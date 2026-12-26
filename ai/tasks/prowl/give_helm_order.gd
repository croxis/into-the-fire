@tool
extends CharacterAction
## Commander of a raiding carrier: whoever has the helm has the standing order that says where
## to keep the ship (CommanderProwl.give_order). FAILURE with nobody at the helm, or no raiding place.


func _generate_name() -> String:
	return "GiveHelmOrder"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderProwl.give_order(get_galaxy(), get_character(), get_ship()) else FAILURE
