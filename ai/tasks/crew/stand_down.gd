@tool
extends BTAction
## Pilot, fight tree: nothing to fight (or it may not): the AI pilot stops
## engaging, and its orders go on. Always FAILURE, so the pilot tree carries on
## with them.


func _generate_name() -> String:
	return "StandDown"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	if character == null:
		return FAILURE
	var pilot := character.ai_pilot
	var current := pilot.engaged_target()
	if current:
		Log.log([character.name, " breaks off from ", current.name], Log.MessageType.INFO)
	elif pilot.is_engaging():
		Log.log([character.name, "'s target is gone"], Log.MessageType.INFO)
	pilot.disengage()
	return FAILURE
