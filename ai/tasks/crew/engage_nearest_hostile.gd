@tool
extends BTAction
## Pilot, fight tree: hands the AI pilot the hostile it should fight
## (Engagement.nearest_hostile: its current target while that qualifies, else
## the nearest in its side's picture within doctrine intercept_range). SUCCESS
## while fighting; FAILURE when there is none.


func _generate_name() -> String:
	return "EngageNearestHostile"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	if character == null:
		return FAILURE
	var pilot := character.ai_pilot
	var current := pilot.engaged_target()
	var target := Engagement.nearest_hostile(character, current)
	if target == null:
		return FAILURE
	if target != current:
		pilot.engage(target)
		Log.log([character.name, " engages ", target.name], Log.MessageType.INFO)
	return SUCCESS
