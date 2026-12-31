@tool
extends CharacterCondition
## Pilot, in a led wing: succeeds while the place it was told to hold, or the ship to cover, is in
## another system, and puts what the travel tree reads on the blackboard, as ChargeElsewhere does. With no
## way there it leaves the wing and goes home.


func _generate_name() -> String:
	return "WingPostElsewhere"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	var given := WingDuty.given_to(character, galaxy)
	var here := System.find_for(get_ship()) if get_ship() else null
	var there := galaxy.zones.get_system(given.system) if given else null
	if here == null or there == null or there == here:
		return FAILURE
	var order := CrewOrders.held_claim(character, galaxy)
	if not EscortDuty.has_way(galaxy, here, there):
		Log.log([character.name, " has no way to its post in ", there.name], Log.MessageType.INFO)
		EscortDuty.drop(galaxy, order, character.pilot_id)
		return FAILURE
	blackboard.set_var(&"travel_objective_id", order.id)
	blackboard.set_var(&"travel_destination", String(there.name))
	blackboard.set_var(&"travel_via_gate_id", 0)
	return SUCCESS
