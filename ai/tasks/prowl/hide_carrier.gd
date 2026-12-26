@tool
extends CharacterAction
## Commander of a raiding carrier: calls everyone home and hides it, or stays hidden for longer
## (CommanderProwl.hide).


func _generate_name() -> String:
	return "HideCarrier"


func _tick(_delta: float) -> Status:
	CommanderProwl.hide(get_galaxy(), get_character(), get_ship())
	return SUCCESS
