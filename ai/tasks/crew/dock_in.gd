@tool
extends CharacterAction
## Pilot, a DOCK order, cleared: flies into the bay it is cleared for
## (AiPilot.dock); DockingPolicy takes the ship in and completes the order.
## RUNNING until then. FAILURE when the carrier has no bay.
##
## The clearance is renewed once, as it starts the slow way in: a cargo shuttle
## takes longer than a clearance lasts to line up and go in, and turned back
## just short of the bay, for good (2026-12-23). Only once, so a pilot that gets
## stuck still loses the bay.

var _renewed := false


func _generate_name() -> String:
	return "DockIn"


func _enter() -> void:
	_renewed = false
	var character := get_character()
	var galaxy := get_galaxy()
	var held := CrewOrders.held_claim(character, galaxy) if galaxy else null
	var carrier := CrewOrders.dock_carrier(galaxy, held) if held else null
	var ship := get_ship()
	if carrier == null or ship == null:
		return
	var lane := carrier.deck.cleared_lane(ship)
	if lane and character.ai_pilot.dock(carrier, ship.global_position, lane):
		Log.log([character.name, " heading home to ", carrier.name, " bay ", lane.name], Log.MessageType.INFO)


func _tick(_delta: float) -> Status:
	var character := get_character()
	if character == null or not character.ai_pilot.has_orders():
		return FAILURE
	if not _renewed and character.ai_pilot.is_going_in():
		_renewed = true
		var galaxy := get_galaxy()
		var held := CrewOrders.held_claim(character, galaxy) if galaxy else null
		var carrier := CrewOrders.dock_carrier(galaxy, held) if held else null
		if carrier and character.current_ship:
			carrier.deck.request_dock(character.current_ship)
	return RUNNING
