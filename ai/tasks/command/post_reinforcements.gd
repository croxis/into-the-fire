@tool
extends CharacterAction
## Commander: keeps a REINFORCE posting for each of its side's other systems
## whose fighters are outnumbered, with doctrine's reinforce_fighters at most
## (CommanderReinforce.keep_posted). After the patrols, which come first.


func _generate_name() -> String:
	return "PostReinforcements"


func _tick(_delta: float) -> Status:
	var commander := get_character()
	var ship := get_ship()
	var galaxy := get_galaxy()
	if ship == null or galaxy == null or ship.faction == null:
		return SUCCESS  # Nothing to post; on to the 1 s wait, not again at once.
	var doctrine := ship.faction.get_doctrine()
	CommanderReinforce.keep_posted(galaxy.state.objectives, commander.pilot_id, ship,
			doctrine.reinforce_fighters if doctrine else 0, ThreatAssessment.now())
	return SUCCESS
