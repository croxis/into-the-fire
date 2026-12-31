@tool
extends CharacterAction
## Pilot, before anything else: one launched from a station or carrier flies straight out of its
## bay (AiPilot.leave_bay) before it turns for its orders or a fight. Fighters that
## turned at once wedged against a trade station's docking arm (2026-12-25) and in the
## Hyperion's bays (2026-12-27), and one
## that drifts back into its only bay stops every launch after it. Off one of Babylon 5's cobra
## arms (AiPilot.leave_arm) they wedged against its fixed upper frame (2026-12-31).
##
## RUNNING until it is clear (CargoRun.LEFT_BAY, BayApproach.CLEAR_OF_ARM), then FAILURE from then on: a pilot
## flying home past the bay later isn't sent out again. Taking a helm makes a new
## tree (Console.occupy), so each launch starts afresh.

var _done := false
var _off_arm := false  # Sent straight out from its arm.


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
	var off := EscortDuty.ship_anywhere(get_galaxy(), character.current_ship.left_arm_of) \
			if character.current_ship.left_arm_of and get_galaxy() else null
	if off:
		return _off_the_arm(character, off)
	var around := CargoRun.bay_around(character.current_ship, null)
	if around.is_empty():
		_finish(character)
		return FAILURE
	if status != RUNNING and not pilot.leave_bay(around.station, around.bay, character.current_ship):
		_done = true
		return FAILURE
	return RUNNING


## As _tick, for a ship on an arm of [param station], or off it.
func _off_the_arm(character: Character, station: Ship) -> Status:
	var ship := character.current_ship
	if BayApproach.is_clear_of_arm(station, ship):
		_finish(character)
		return FAILURE
	if not ship.freeze and not _off_arm:
		_off_arm = true
		character.ai_pilot.leave_arm(station, ship)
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
