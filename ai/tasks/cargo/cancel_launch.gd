@tool
extends CharacterAction
## Crew: no longer waits for a launch bay, as what it was to fly out for changed. Always SUCCESS.


func _generate_name() -> String:
	return "CancelLaunch"


func _tick(_delta: float) -> Status:
	var ship := get_ship()
	if ship:  # Not when they went home as a passenger (CargoRun).
		ship.deck.cancel_launch(get_character())
	return SUCCESS
