@tool
extends CharacterAction
## Commander: offers wing missions to the players of its side (WingMissions.keep_offered): a patrol while
## its base is threatened, an escort for a cargo ship that has just left. After SendCargoRuns.


func _generate_name() -> String:
	return "PostWingMissions"


func _tick(_delta: float) -> Status:
	var ship := get_ship()
	var galaxy := get_galaxy()
	if ship and galaxy:
		WingMissions.keep_offered(galaxy, ship)
	return SUCCESS  # Always: on to the next.
