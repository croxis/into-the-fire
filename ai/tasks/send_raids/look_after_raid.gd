@tool
extends CharacterAction
## Commander of a raiding carrier: ends the raid that is out once it is over
## (CommanderRaid.look_after_raid).


func _generate_name() -> String:
	return "LookAfterRaid"


func _tick(_delta: float) -> Status:
	CommanderRaid.look_after_raid(get_galaxy(), get_ship())
	return SUCCESS
