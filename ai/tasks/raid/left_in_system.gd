@tool
extends CharacterCondition
## Pilot, a RAID: its ship is in a star system, not hyperspace, and its way home begins at the gate
## there. Puts what the travel tasks read on the blackboard, as HasReinforceOrder does. The raid need
## not be over: nothing keeps a Raider there.


func _generate_name() -> String:
	return "LeftInSystem"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	var order := RaidDuty.held_by(character, galaxy)
	if order == null or not RaidDuty.is_in_a_system(character, galaxy):
		return FAILURE
	blackboard.set_var(&"travel_objective_id", order.id)
	blackboard.set_var(&"travel_destination", String(galaxy.zones.hyperspace().name) if galaxy.zones.hyperspace() else "")
	blackboard.set_var(&"travel_via_gate_id", 0)
	return SUCCESS
