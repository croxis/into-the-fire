@tool
extends BTAction
## Pilot: fights a hostile in range on its own (Engagement.think). Succeeds
## while fighting, so its orders wait; fails when there is nothing to fight.


func _generate_name() -> String:
	return "EngageHostiles"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	if character == null:
		return FAILURE
	return SUCCESS if Engagement.think(character) else FAILURE
