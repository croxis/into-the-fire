@tool
extends CharacterCondition
## Wing leader: half the wing or more is shot down, or gone home damaged (WingLeader.half_is_lost).


func _generate_name() -> String:
	return "HalfWingLost"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	return SUCCESS if WingLeader.half_is_lost(galaxy, WingLeader.wing_of(get_character(), galaxy)) else FAILURE
