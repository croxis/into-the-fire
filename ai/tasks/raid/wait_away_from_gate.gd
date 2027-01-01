@tool
extends CharacterAction
## Pilot, a RAID, on its way home from a star system: while the gate can't take it for a while
## (RaidDuty.keeps_away), waits well away from it, moving with it. RUNNING meanwhile; FAILURE when it
## is time to go to the gate (the tree's next branch).

var _waiting := false


func _generate_name() -> String:
	return "WaitAwayFromGate"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var ship := get_ship()
	var gate := NpcTravel.gate_for(ship, 0) if ship else null
	if gate == null or not RaidDuty.keeps_away(ship, gate, _waiting):
		_waiting = false
		return FAILURE
	if not _waiting or not character.ai_pilot.has_orders():
		_waiting = true
		var order := RaidDuty.held_by(character, get_galaxy())
		var place := maxi(0, (order.params.places as Array).find(character.pilot_id)) if order else 0
		var system := System.find_for(ship)
		# Beside the gate's place, not anchored to the gate itself: that is how a gate knows who is
		# coming (AiPilot.is_bound_for), and it would stay open for them, and recharge later.
		var body := system.body_at(gate.global_position)
		character.ai_pilot.fly_to_beside(system, body, RaidDuty.place_away(ship, gate, place) - system.body_position(body))
		Log.log([character.name, " waits away from ", gate.name], Log.MessageType.INFO)
	return RUNNING


## Left for anything else (a fight, its ride): afterwards it looks afresh.
func _exit() -> void:
	_waiting = false
