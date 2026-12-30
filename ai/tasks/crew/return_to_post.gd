@tool
extends CharacterAction
## Pilot, with an order to (HasPostOrder): flies its ship to its post (ShipPost), beside the
## body it is stationed at. There, the order is completed and HoldStation keeps it there.


func _generate_name() -> String:
	return "ReturnToPost"


func _enter() -> void:
	var ship := get_ship()
	if ship and ship.post:
		get_character().ai_pilot.fly_to_beside(System.find_for(ship), ship.post.body_id, ship.post.offset)


func _tick(_delta: float) -> Status:
	var character := get_character()
	var order := ShipPost.order_for(get_galaxy(), character)
	if order == null:
		return FAILURE
	if not character.ai_pilot.is_done():
		return RUNNING
	get_galaxy().state.objectives.complete(order.id)
	return SUCCESS
