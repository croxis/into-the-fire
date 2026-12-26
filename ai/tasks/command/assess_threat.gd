@tool
extends CharacterAction
## Commander: remembers the hostile contacts its side sees, then rates the
## threat to its ship into the blackboard (ThreatAssessment).

@export var out_threat: StringName = &"threat"


func _generate_name() -> String:
	return "AssessThreat -> %s" % LimboUtility.decorate_var(out_threat)


func _tick(_delta: float) -> Status:
	var ship := get_ship()
	if ship == null:
		return FAILURE
	var now := ThreatAssessment.now()
	ThreatAssessment.observe(ship, now)
	blackboard.set_var(out_threat, ThreatAssessment.threat_to(ship, now))
	return SUCCESS
