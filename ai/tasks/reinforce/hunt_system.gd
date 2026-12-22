@tool
extends BTAction
## Reinforce, in the system to help: hunts the hostiles its side remembers
## there (ThreatMemory). RUNNING while there are any: it flies to where the one
## seen last was, then searches round about (HuntSearch); found, the fight tree
## takes over, and this carries on after. A place searched in vain is no threat
## any more. SUCCESS once none is left, or the pilot is too damaged to fight
## (Engagement.retreating), or the gate is gone: time to go home. Flown relative to the system's gate,
## which may ride rails.

## Where the hostile it looks for was, relative to the gate; INF for none yet.
## Kept on the task: a fight leaves and re-enters it, and it is only in this system.
var _local := Vector3.INF
var _leg := 0
var _flying_to := Vector3.INF
var _near_since := INF  # When it came near this point, seconds (HuntSearch.NEAR).


func _generate_name() -> String:
	return "HuntSystem"


func _enter() -> void:
	_near_since = INF  # Time spent fighting is not time spent looking.


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var order := CommanderReinforce.order_for(character, galaxy)
	var ship := character.current_ship if character else null
	var system := System.find_for(ship) if ship else null
	var side := galaxy.factions.get_by_id(order.faction_id) if order else null
	var gate := ThreatMemory.gate_of(system) if system else null
	if side == null or system == null:
		return FAILURE
	var doctrine := side.get_doctrine()
	if gate == null or (doctrine and Engagement.retreating(ship, doctrine)):
		return SUCCESS
	var at := PatrolRoute.anchor_frame(gate).affine_inverse() * ship.global_position
	var threats := ThreatMemory.threats_in(side, String(system.name))
	var id := HuntSearch.pick(threats, at)
	if id == 0:
		return SUCCESS
	var seen_at: Vector3 = threats[id]["local"]
	if not _local.is_finite() or _local.distance_to(seen_at) > CommanderIntercept.FOLLOW_DISTANCE:
		_local = seen_at  # Another, or seen somewhere new: look there.
		_leg = 0
		_near_since = INF
	var legs := HuntSearch.legs(_local)
	var now := ThreatAssessment.now()
	var distance := at.distance_to(legs[_leg])
	_near_since = minf(_near_since, now) if distance <= HuntSearch.NEAR else INF
	if distance <= HuntSearch.REACHED or now - _near_since >= HuntSearch.LOOK_SECONDS:
		_leg += 1
		_near_since = INF
		if _leg == legs.size():
			ThreatMemory.searched(side, String(system.name), _local, HuntSearch.RADIUS)
			Log.log([character.name, " found nothing in ", system.title()], Log.MessageType.INFO)
			_local = Vector3.INF
			return RUNNING  # On to the next place, or done, next tick.
	if _flying_to != legs[_leg] or not character.ai_pilot.has_orders():
		_flying_to = legs[_leg]
		var route: Array[Vector3] = [_flying_to]
		character.ai_pilot.follow(route, false, gate)
		Log.log([character.name, " hunting in ", system.title(), ": point ", _leg + 1, " of ", legs.size()],
				Log.MessageType.INFO)
	return RUNNING
