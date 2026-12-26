@tool
extends CharacterAction
## Commander of a raiding carrier: sends it to another raiding place (CommanderProwl.move_on).
## FAILURE when no other is free: it stays.


func _generate_name() -> String:
	return "MoveOn"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderProwl.move_on(get_galaxy(), get_character(), get_ship()) else FAILURE
