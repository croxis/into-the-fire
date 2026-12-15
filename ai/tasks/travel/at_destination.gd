@tool
extends BTCondition
## Travel: succeeds when the ship is in its destination system (NpcTravel.leg).


func _generate_name() -> String:
	return "AtDestination"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	if galaxy == null or character.current_ship == null:
		return FAILURE
	var destination: String = blackboard.get_var(&"travel_destination", "", false)
	return SUCCESS if NpcTravel.leg(character.current_ship, destination, galaxy) == NpcTravel.Leg.DESTINATION \
			else FAILURE
