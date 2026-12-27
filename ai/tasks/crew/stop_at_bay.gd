@tool
extends CharacterAction
## Pilot, docking, at the bay's approach point: stops there. SUCCESS once it is slow
## enough to go in; FAILURE when it is no longer docking.


func _generate_name() -> String:
	return "StopAtBay"


func _tick(_delta: float) -> Status:
	var ship := get_ship()
	var docking := get_character().ai_pilot.docking() if ship else null
	if docking == null:
		return FAILURE
	docking.stage = BayDocking.Stage.STOP
	return SUCCESS if docking.is_lined_up(ship) else RUNNING
