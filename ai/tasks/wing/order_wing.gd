@tool
extends CharacterAction
## Wing leader: gives the whole wing [member order], once (WingLeader.tell). Return to base ends the wing, and
## calls its mission off.

@export var order := LedWings.Order.FORM_UP


func _generate_name() -> String:
	return "OrderWing %s" % LedWings.Order.find_key(order)


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	WingLeader.tell(character, galaxy, WingLeader.wing_of(character, galaxy), order)
	return SUCCESS
