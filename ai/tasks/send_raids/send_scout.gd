@tool
extends CharacterAction
## Commander of a raiding carrier: sends a scout along the beam (CommanderRaid.send_scout).


func _generate_name() -> String:
	return "SendScout"


func _tick(_delta: float) -> Status:
	return SUCCESS if CommanderRaid.send_scout(get_galaxy(), get_character(), get_ship()) else FAILURE
