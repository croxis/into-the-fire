@tool
extends CharacterAction
## Commander: keeps one hyperspace patrol posting round its ship with doctrine's
## hyperspace_patrol slots (HyperspacePatrol.keep_posted); none far from a gate,
## or where its system has no beacon with a beam.


func _generate_name() -> String:
	return "PostHyperspacePatrol"


func _tick(_delta: float) -> Status:
	var commander := get_character()
	var ship := get_ship()
	var galaxy := get_galaxy()
	if ship == null or galaxy == null or ship.faction == null:
		return SUCCESS  # Nothing to post; on to the 1 s wait, not again at once.
	var doctrine := ship.faction.get_doctrine()
	HyperspacePatrol.keep_posted(galaxy.state.objectives, commander.pilot_id, ship,
			doctrine.hyperspace_patrol if CommanderPatrol.by_gate(doctrine, ship) else 0)
	return SUCCESS
