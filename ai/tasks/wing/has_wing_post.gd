@tool
extends CharacterCondition
## Pilot, in a led wing: was told to hold somewhere, or to cover another ship than the leader's
## (WingDuty.has_post), so it doesn't fly beside the leader.


func _generate_name() -> String:
	return "HasWingPost"


func _tick(_delta: float) -> Status:
	return SUCCESS if WingDuty.has_post(get_character(), get_galaxy()) else FAILURE
