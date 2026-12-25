@tool
extends BTAction
## Commander of a carrier in hyperspace: sends a scout, then raids, at cargo ships on
## the beam (CommanderRaid; doctrine's raid_fighters, 0 for none).


func _generate_name() -> String:
	return "SendRaids"


func _tick(_delta: float) -> Status:
	var commander := CommanderPatrol.character_of(agent)
	var ship := commander.current_ship if commander else null
	var galaxy := Galaxy.find_for(ship) if ship else null
	if galaxy:
		CommanderRaid.think(galaxy, commander, ship)
	return SUCCESS  # Always: on to the 1 s wait.
