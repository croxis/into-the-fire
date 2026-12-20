@tool
extends BTAction
## Crew: a pilot on patrol breaks off for an intercept it can take
## (CrewOrders.break_off_for_intercept). Succeeds when it did; fails with no
## patrol held or nothing to break off for.


func _generate_name() -> String:
	return "BreakOffForIntercept"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	if galaxy == null:
		return FAILURE
	return SUCCESS if CrewOrders.break_off_for_intercept(character, galaxy) else FAILURE
