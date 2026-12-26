@tool
extends CharacterAction
## Commander of a raiding carrier: calls home the scouts of carriers that can't raid any more
## (CommanderRaid.call_scouts_home).


func _generate_name() -> String:
	return "CallScoutsHome"


func _tick(_delta: float) -> Status:
	CommanderRaid.call_scouts_home(get_galaxy(), get_ship())
	return SUCCESS
