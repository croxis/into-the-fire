@tool
extends BTAction
## Commander: keeps one INTERCEPT posting for each hostile contact its side
## remembers near its ship, with the doctrine's fighters_per_contact slots
## (CommanderIntercept.keep_intercepts_posted).


func _generate_name() -> String:
	return "PostInterceptObjectives"


func _tick(_delta: float) -> Status:
	var commander := CommanderPatrol.character_of(agent)
	var ship := commander.current_ship if commander else null
	var galaxy := Galaxy.find_for(ship) if ship else null
	if galaxy == null or ship.faction == null:
		return FAILURE
	var doctrine: FactionDoctrine = ship.faction.doctrine
	var radius := doctrine.patrol_radius if doctrine else 20000.0
	var each := doctrine.fighters_per_contact if doctrine else 0
	CommanderIntercept.keep_intercepts_posted(galaxy.state.objectives, commander.pilot_id, ship,
			each, radius)
	return SUCCESS
