@tool
extends CharacterCondition
## Pilot: succeeds while this character is ordered to take its ship back to its post
## (RETURN_TO_POST), and it can: it has one, in this system, and isn't docked.


func _generate_name() -> String:
	return "HasPostOrder"


func _tick(_delta: float) -> Status:
	var ship := get_ship()
	var galaxy := get_galaxy()
	if ship == null or ship.post == null or ship.is_docked() or ShipPost.order_for(galaxy, get_character()) == null:
		return FAILURE
	return SUCCESS if galaxy.zones.system_for_content(ship.post.system) == System.find_for(ship) else FAILURE
