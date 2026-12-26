@tool
extends CharacterAction
## Commander of a raiding carrier: sends a raid at a cargo ship its side sees
## (CommanderRaid.send_raid). FAILURE with none it can catch.


func _generate_name() -> String:
	return "SendRaid"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderRaid.send_raid(get_galaxy(), get_character(), get_ship()) else FAILURE
