@tool
extends CharacterAction
## Commander of a hidden carrier: sends it back to its place (CommanderProwl.come_out).


func _generate_name() -> String:
	return "ComeOut"


func _tick(_delta: float) -> Status:
	CommanderProwl.come_out(get_galaxy(), get_character(), get_ship())
	return SUCCESS
