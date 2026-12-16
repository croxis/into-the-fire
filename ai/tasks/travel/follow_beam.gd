@tool
extends BTAction
## Travel, hyperspace leg: follows the tachyon beam to the destination's beacon
## (AiPilot.follow_beam), aiming to stop NpcTravel.EXIT_HOLD_DISTANCE short of
## it. RUNNING until within the beacon's arrival range (15 km, the calm zone),
## then SUCCESS; the pilot keeps braking toward its hold point meanwhile.
## FAILURE when the destination has no beacon to fly to. Left any way but
## SUCCESS (the order cancelled, a fight, the beacon gone), the pilot comes to
## a stop rather than drift on: hyperspace has no autobreak.


func _generate_name() -> String:
	return "FollowBeam"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	var galaxy := Galaxy.find_for(character) if character else null
	if ship == null or galaxy == null:
		return FAILURE
	var destination: String = blackboard.get_var(&"travel_destination", "", false)
	var route := NpcTravel.beacon_route(galaxy, destination)
	var beacon := NpcTravel.beacon_place(galaxy, destination)
	if route == null or not beacon.is_finite():
		return FAILURE
	if ship.global_position.distance_to(beacon) <= route.arrival_range:
		return SUCCESS
	if not character.ai_pilot.following_beam_to(beacon):  # Not one to elsewhere (a patrol's last turn).
		character.ai_pilot.follow_beam(beacon, NpcTravel.EXIT_HOLD_DISTANCE)
		Log.log([character.name, " following the beam to ", destination], Log.MessageType.INFO)
	return RUNNING


func _exit() -> void:
	if get_status() == SUCCESS:
		return  # Done: it brakes on into the hold.
	var character := CommanderPatrol.character_of(agent)
	if character and character.ai_pilot.following_beam():
		character.ai_pilot.halt()
