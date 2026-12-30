@tool
extends CharacterAction
## Commander: keeps one patrol posting round its ship with slots for the
## fighters wanted that aren't out yet (CommanderPatrol.keep_patrol_posted).
## Pilots claim it themselves; when fewer are wanted it recalls the surplus.
## Where doctrine sets patrols for such a base, even of none, also one only players may take
## (keep_player_patrol_posted), and by a gate a hyperspace one.

@export var fighters_wanted_var: StringName = &"fighters_wanted"


func _generate_name() -> String:
	return "PostPatrolObjective (%s)" % LimboUtility.decorate_var(fighters_wanted_var)


func _tick(_delta: float) -> Status:
	var commander := get_character()
	var ship := get_ship()
	var galaxy := get_galaxy()
	if ship == null or galaxy == null or ship.faction == null:
		return FAILURE
	var doctrine := ship.faction.get_doctrine()
	var radius := doctrine.patrol_radius if doctrine else 20000.0
	CommanderPatrol.keep_patrol_posted(galaxy.state.objectives, commander.pilot_id, ship,
			blackboard.get_var(fighters_wanted_var, 0), radius)
	if doctrine and doctrine.patrols_of(ship):
		CommanderPatrol.keep_player_patrol_posted(galaxy.state.objectives, ship, radius)
		HyperspacePatrol.keep_player_patrol_posted(galaxy.state.objectives, ship,
				CommanderPatrol.by_gate(doctrine, ship))
	return SUCCESS
