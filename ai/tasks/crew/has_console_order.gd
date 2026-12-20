@tool
extends BTCondition
## Crew: the character was ordered to man a console (not a ready room), and
## takes no posting while it has that order (CrewOrders.has_console_order).


func _generate_name() -> String:
	return "HasConsoleOrder"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	if galaxy == null:
		return FAILURE
	return SUCCESS if CrewOrders.has_console_order(character, galaxy) else FAILURE
