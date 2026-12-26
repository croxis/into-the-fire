@tool
extends CharacterCondition
## Travel: succeeds when the ship is in its destination system (NpcTravel.leg).


func _generate_name() -> String:
	return "AtDestination"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	if galaxy == null or character.current_ship == null:
		return FAILURE
	var destination: String = blackboard.get_var(&"travel_destination", "", false)
	return SUCCESS if NpcTravel.leg(character.current_ship, destination, galaxy) == NpcTravel.Leg.DESTINATION \
			else FAILURE
