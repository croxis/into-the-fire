@tool
extends BTAction
## Pilot, a DOCK order, cleared: flies into the bay it is cleared for
## (AiPilot.dock); DockingPolicy takes the ship in and completes the order.
## RUNNING until then. FAILURE when the carrier has no bay.


func _generate_name() -> String:
	return "DockIn"


func _enter() -> void:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var held := CrewOrders.held_claim(character, galaxy) if galaxy else null
	var carrier := CrewOrders.dock_carrier(galaxy, held) if held else null
	var ship := character.current_ship if character else null
	if carrier == null or ship == null:
		return
	var lane := carrier.deck.cleared_lane(ship)
	if lane and character.ai_pilot.dock(carrier, ship.global_position, lane):
		Log.log([character.name, " heading home to ", carrier.name, " bay ", lane.name], Log.MessageType.INFO)


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	return RUNNING if character and character.ai_pilot.has_orders() else FAILURE
