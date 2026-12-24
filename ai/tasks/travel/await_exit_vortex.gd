@tool
extends BTAction
## Travel, hyperspace leg: RUNNING until the exit to the destination (a yellow
## entry at its beacon, NpcTravel.exit_vortex) is fully open, then SUCCESS.
## Meanwhile it asks the beacon for it (BeaconRoute.ask_for_exit), so the gate
## opens for this ship once it can (recharging, or open for something else:
## it waits), even if it was never further out. FAILURE when the destination
## has no beacon.

var _waiting_logged := false


func _generate_name() -> String:
	return "AwaitExitVortex"


func _enter() -> void:
	_waiting_logged = false


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	var galaxy := Galaxy.find_for(character) if character else null
	var destination: String = blackboard.get_var(&"travel_destination", "", false)
	var route := NpcTravel.beacon_route(galaxy, destination) if ship and galaxy else null
	if route == null:
		return FAILURE
	route.ask_for_exit(ship)  # Even if open, for another ship: it stays open while one is arriving.
	if NpcTravel.point_open(NpcTravel.exit_vortex(galaxy, destination), NetworkTime.tick) == true:
		return SUCCESS
	if not _waiting_logged:
		Log.log([character.name, " waits by ", route.object.name, " for the exit"], Log.MessageType.INFO)
		_waiting_logged = true
	return RUNNING
