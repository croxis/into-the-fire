@tool
extends CharacterAction
## Commander of a raiding carrier: calls home its pilots left in a star system without orders
## (CommanderRaid.call_strays_home).


func _generate_name() -> String:
	return "CallStraysHome"


func _tick(_delta: float) -> Status:
	CommanderRaid.call_strays_home(get_galaxy(), get_ship())
	return SUCCESS
