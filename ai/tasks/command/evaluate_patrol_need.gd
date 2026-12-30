@tool
extends CharacterAction
## Commander: how many fighters its side's doctrine wants out, where its ship is and
## at the threat AssessThreat found (CommanderPatrol.wanted_fighters).

@export var threat_var: StringName = &"threat"
@export var out_fighters_wanted: StringName = &"fighters_wanted"


func _generate_name() -> String:
	return "EvaluateFighterNeed -> %s" % LimboUtility.decorate_var(out_fighters_wanted)


func _tick(_delta: float) -> Status:
	var ship := get_ship()
	if ship == null:
		return FAILURE
	var side := ship.faction
	var doctrine := side.get_doctrine() if side else null
	blackboard.set_var(out_fighters_wanted,
			CommanderPatrol.wanted_fighters(doctrine, ship, blackboard.get_var(threat_var, 0.0)))
	return SUCCESS
