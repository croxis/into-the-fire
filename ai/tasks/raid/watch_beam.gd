@tool
extends CharacterAction
## Pilot, a SCOUT: out along the beam, then aside of it to its post, and watches there.
## What it sees its whole side sees. RUNNING while it holds the order.

func _generate_name() -> String:
	return "WatchBeam"


func _tick(_delta: float) -> Status:
	var character := get_character()
	var galaxy := get_galaxy()
	var order := CrewOrders.held_claim(character, galaxy) if galaxy else null
	if order == null or order.type != Objective.Type.SCOUT:
		return FAILURE
	RaidDuty.fly_along(character, order, order.params.position)
	return RUNNING
