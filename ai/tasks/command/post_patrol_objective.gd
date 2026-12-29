@tool
extends CharacterAction
## Commander: keeps one patrol posting round its ship with slots for the
## fighters wanted that aren't out yet (CommanderPatrol.keep_patrol_posted).
## Pilots claim it themselves; when fewer are wanted it recalls the surplus.
## Where doctrine has a standing patrol, also one only players may take
## (keep_player_patrol_posted).

@export var fighters_wanted_var: StringName = &"fighters_wanted"


func _generate_name() -> String:
	return "PostPatrolObjective (%s)" % LimboUtility.decorate_var(fighters_wanted_var)


func _tick(_delta: float) -> Status:
	var commander := get_character()
	var ship := get_ship()
	var galaxy := get_galaxy()
	if ship == null or galaxy == null or ship.faction == null:
		return FAILURE
	var doctrine: FactionDoctrine = ship.faction.doctrine
	var radius := doctrine.patrol_radius if doctrine else 20000.0
	CommanderPatrol.keep_patrol_posted(galaxy.state.objectives, commander.pilot_id, ship,
			blackboard.get_var(fighters_wanted_var, 0), radius)
	if doctrine and doctrine.minimum_patrol_fighters > 0:
		CommanderPatrol.keep_player_patrol_posted(galaxy.state.objectives, ship, radius)
		HyperspacePatrol.keep_player_patrol_posted(galaxy.state.objectives, ship)
	return SUCCESS
