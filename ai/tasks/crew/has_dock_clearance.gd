@tool
extends BTCondition
## Pilot, a DOCK order: deck control has cleared the ship for a bay of the
## carrier (cleared_lane: only looks, never renews it, so a clearance the pilot
## sits on lapses and it asks again).


func _generate_name() -> String:
	return "HasDockClearance"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var held := CrewOrders.held_claim(character, galaxy) if galaxy else null
	var carrier := CrewOrders.dock_carrier(galaxy, held) if held else null
	var ship := character.current_ship if character else null
	if carrier == null or ship == null:
		return FAILURE
	return SUCCESS if carrier.deck.cleared_lane(ship) != null else FAILURE
