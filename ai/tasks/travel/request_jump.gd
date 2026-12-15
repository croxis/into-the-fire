@tool
extends BTAction
## Travel, origin leg: asks the gate (travel_gate_id) to open, server-side
## (NpcTravel.request_jump: JumpGateControl's own checks). SUCCESS when it is
## opening or open; FAILURE when refused (recharging): the tree's Cooldown and
## RepeatUntilSuccess around it ask again a little later.

var _last_refusal := ""  # Logged once, not on every retry.


func _generate_name() -> String:
	return "RequestJump"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	var gate := NpcTravel.gate_by_id(ship, blackboard.get_var(&"travel_gate_id", 0, false)) if ship else null
	if gate == null:
		return FAILURE
	var why := NpcTravel.request_jump(ship, gate, NetworkTime.tick)
	if why:
		if why.get_slice(",", 0) != _last_refusal.get_slice(",", 0):
			Log.log([character.name, " waits at ", gate.name, ": ", why], Log.MessageType.INFO)
		_last_refusal = why
		return FAILURE
	_last_refusal = ""
	return SUCCESS
