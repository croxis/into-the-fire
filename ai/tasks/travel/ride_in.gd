@tool
extends CharacterAction
## Travel: RUNNING while the ship rides into a vortex (its EntryRide: no one
## aboard controls it) until hyperspace takes it, so nothing else is flown
## meanwhile; FAILURE otherwise. The jump then makes a new character, whose
## tree starts on the leg it is on.


func _generate_name() -> String:
	return "RideIn"


func _tick(_delta: float) -> Status:
	var ship := get_ship()
	return RUNNING if ship and ship.rides.entry else FAILURE
