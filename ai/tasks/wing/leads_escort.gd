@tool
extends CharacterCondition
## Wing leader: the mission is an escort, not a patrol.


func _generate_name() -> String:
	return "LeadsEscort"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var mission := galaxy.led_wings.missions.of(WingLeader.wing_of(get_character(), galaxy))
	return SUCCESS if mission and WingMissions.is_kind(mission, WingMissions.ESCORT) else FAILURE
