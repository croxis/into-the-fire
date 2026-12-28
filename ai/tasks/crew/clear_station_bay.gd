@tool
extends CharacterAction
## Pilot, before anything else: one launched from a station or carrier flies straight out of its
## bay (AiPilot.leave_bay) before it turns for its orders or a fight. Fighters that
## turned at once wedged against a trade station's docking arm (2026-12-25) and in the
## Hyperion's bays (2026-12-27), and one
## that drifts back into its only bay stops every launch after it.
##
## RUNNING until it is clear (CargoRun.LEFT_BAY), then FAILURE from then on: a pilot
## flying home past the bay later isn't sent out again. Taking a helm makes a new
## tree (Console.occupy), so each launch starts afresh.

var _done := false


func _generate_name() -> String:
	return "ClearStationBay"


func _tick(_delta: float) -> Status:
	if _done:
		return FAILURE
	var character := get_character()
	if character == null or character.current_ship == null:
		return FAILURE
	var pilot := character.ai_pilot
	if status != RUNNING and pilot.has_orders():
		_done = true  # Not just launched: under way already, maybe into this very bay.
		return FAILURE
	var around := CargoRun.bay_around(character.current_ship, null)
	if around.is_empty():
		_finish(character)
		return FAILURE
	if status != RUNNING and not pilot.leave_bay(around.station, around.bay, character.current_ship):
		_done = true
		return FAILURE
	return RUNNING


## Clear: its orders send it on this same tick. One with none brakes and holds there:
## hands off, it would coast away for good.
func _finish(character: Character) -> void:
	_done = true
	if status != RUNNING:
		return
	var galaxy := get_galaxy()
	if galaxy and CrewOrders.held_claim(character, galaxy):
		character.ai_pilot.stop()
	else:
		character.ai_pilot.halt()
