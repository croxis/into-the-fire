@tool
extends BTAction
## Travel, hyperspace leg: within the destination beacon's arrival range, sends
## the pilot to hold NpcTravel.EXIT_HOLD_DISTANCE from the beacon, beside the beam
## (NpcTravel.exit_hold; in the calm zone: no current to hold against), and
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
	var hold := NpcTravel.exit_hold(galaxy, blackboard.get_var(&"travel_destination", "", false), ship)
	if not hold.is_finite():
		return FAILURE
	character.ai_pilot.fly_to(hold)
	character.ai_pilot.face(NpcTravel.beacon_place(galaxy, blackboard.get_var(&"travel_destination", "", false)) - hold)
	return SUCCESS
