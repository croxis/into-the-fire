@tool
extends CharacterAction
## Crew, a CARGO_RUN with nothing to do here: stays aboard while a threat it ran from is about
## (CargoAlarm.waits_aboard). FAILURE when there is none: it launches.


func _generate_name() -> String:
	return "WaitUntilClear"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var run := CargoRun.held_by(get_character(), galaxy)
	return SUCCESS if CargoAlarm.waits_aboard(get_character(), galaxy, run) else FAILURE
