@tool
extends CharacterAction
## Crew and pilots: an NPC wing commander takes a wing mission its base offers, off its patrol too, and leads
## it (WingMissions.take_as_npc). Fails for everyone else.


func _generate_name() -> String:
	return "TakeWingMission"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	return SUCCESS if character.wing_commander and galaxy and galaxy.led_wings.missions.take_as_npc(character) else FAILURE
