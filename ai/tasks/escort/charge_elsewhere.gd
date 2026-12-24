@tool
extends BTCondition
## Pilot, an ESCORT: succeeds while its charge is in another system than it is, out flying
## or docked (left behind at a gate), and puts what the travel tree reads on the blackboard
## as plain data (a jump makes a new character). With the charge in hyperspace, that is
## where it goes: once there, it is beside it again and the travel tree is left. With no
## way there (a gate destroyed) it leaves the escort and goes home. Looked at twice a
## second: with the charge docked, it goes through every system's hangars.

const LOOK_TICKS := 30

var _looked_at := -1
var _last := FAILURE


func _generate_name() -> String:
	return "ChargeElsewhere"


func _tick(_delta: float) -> Status:
	var now := NetworkTime.tick
	if _looked_at >= 0 and now >= _looked_at and now - _looked_at < LOOK_TICKS:
		return _last
	_looked_at = now
	_last = _look()
	return _last


func _look() -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	var galaxy := Galaxy.find_for(character) if character else null
	var order := EscortDuty.held_by(character, galaxy)
	var there := EscortDuty.system_to_reach(galaxy, order, ship) if order and ship else null
	if there == null:
		return FAILURE
	if not EscortDuty.has_way(galaxy, System.find_for(ship), there):
		Log.log([character.name, " has no way to its charge in ", there.name], Log.MessageType.INFO)
		EscortDuty.drop(galaxy, order, character.pilot_id)
		return FAILURE
	blackboard.set_var(&"travel_objective_id", order.id)
	blackboard.set_var(&"travel_destination", String(there.name))
	blackboard.set_var(&"travel_via_gate_id", 0)
	return SUCCESS
