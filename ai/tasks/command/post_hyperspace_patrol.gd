@tool
extends BTAction
## Commander: keeps one hyperspace patrol posting round its ship with doctrine's
## hyperspace_patrol slots (HyperspacePatrol.keep_posted); none where its system
## has no beacon with a beam.


func _generate_name() -> String:
	return "PostHyperspacePatrol"


func _tick(_delta: float) -> Status:
	var commander := CommanderPatrol.character_of(agent)
	var ship := commander.current_ship if commander else null
	var galaxy := Galaxy.find_for(ship) if ship else null
	if galaxy == null or ship.faction == null:
		return SUCCESS  # Nothing to post; on to the 1 s wait, not again at once.
	var doctrine := ship.faction.get_doctrine()
	HyperspacePatrol.keep_posted(galaxy.state.objectives, commander.pilot_id, ship,
			doctrine.hyperspace_patrol if doctrine else 0)
	return SUCCESS
