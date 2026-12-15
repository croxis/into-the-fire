@tool
extends BTAction
## Travel: RUNNING while the ship rides into a vortex (its EntryRide: no one
## aboard controls it) until hyperspace takes it, so nothing else is flown
## meanwhile; FAILURE otherwise. The jump then makes a new character, whose
## tree starts on the leg it is on.


func _generate_name() -> String:
	return "RideIn"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var ship := character.current_ship if character else null
	return RUNNING if ship and ship.entry_ride else FAILURE
