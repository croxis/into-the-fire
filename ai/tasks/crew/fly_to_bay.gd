@tool
extends CharacterAction
## Pilot, a DOCK order, cleared: flies to the approach point of the bay it is cleared for
## (AiPilot.dock). SUCCESS there. FAILURE when the carrier has no bay. However the way in
## was left (a fight, a lapsed clearance), it starts from here again.


func _generate_name() -> String:
	return "FlyToBay"


func _enter() -> void:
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
	var ship := get_ship()
	var docking := get_character().ai_pilot.docking() if ship else null
	if docking == null:
		return FAILURE
	return SUCCESS if docking.is_at_approach(ship) else RUNNING
