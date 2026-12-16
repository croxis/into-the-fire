@tool
extends BTAction
## Travel, hyperspace leg: within the destination beacon's arrival range, sends
## the pilot to hold NpcTravel.EXIT_HOLD_DISTANCE short of the beacon, on the
## side it came from (in the calm zone: no current to hold against), and
## succeeds at once; it keeps holding there while AwaitExitVortex waits. The
## exit opens at the beacon facing the ship, so the hold is on its axis.


func _generate_name() -> String:
	return "HoldNearBeacon"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	var galaxy := Galaxy.find_for(character) if character else null
	if ship == null or galaxy == null:
		return FAILURE
	var beacon := NpcTravel.beacon_place(galaxy, blackboard.get_var(&"travel_destination", "", false))
	if not beacon.is_finite():
		return FAILURE
	var out := ship.global_position - beacon
	if out.length_squared() < 1.0:
		out = ship.global_basis.z  # On the beacon itself: back the way it faces from.
	character.ai_pilot.fly_to(beacon + out.normalized() * NpcTravel.EXIT_HOLD_DISTANCE)
	return SUCCESS
