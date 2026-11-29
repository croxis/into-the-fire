@tool
extends BTAction
## Commander: remembers the hostile contacts its side sees, then rates the
## threat to its ship into the blackboard (ThreatAssessment).

@export var out_threat: StringName = &"threat"


func _generate_name() -> String:
	return "AssessThreat -> %s" % LimboUtility.decorate_var(out_threat)


func _tick(_delta: float) -> Status:
	var commander := CommanderPatrol.character_of(agent)
	if commander == null or commander.current_ship == null:
		return FAILURE
	var now := Time.get_ticks_msec() / 1000.0
	ThreatAssessment.observe(commander.current_ship, now)
	blackboard.set_var(out_threat, ThreatAssessment.threat_to(commander.current_ship, now))
	return SUCCESS
