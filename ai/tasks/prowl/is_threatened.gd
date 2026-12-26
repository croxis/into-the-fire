@tool
extends CharacterCondition
## Commander of a raiding carrier: its side sees a stronger force near (CommanderProwl.in_danger).


func _generate_name() -> String:
	return "IsThreatened"


func _tick(_delta: float) -> Status:
	var galaxy := get_galaxy()
	var ship := get_ship()
	var place := CommanderProwl.place_of(galaxy, CommanderProwl.order_of(galaxy, ship))
	return SUCCESS if CommanderProwl.in_danger(galaxy, ship, place) else FAILURE
