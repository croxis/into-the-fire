@tool
extends BTCondition
## Crew: the objective this character has claimed is of [member type].

@export var type: Objective.Type = Objective.Type.PATROL


func _generate_name() -> String:
	return "Holds %s" % Objective.Type.keys()[type]


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	if galaxy == null:
		return FAILURE
	var held := CrewOrders.held_claim(character, galaxy)
	return SUCCESS if held and held.type == type else FAILURE
