@tool
extends BTAction
## Crew: aboard a carrier with a patrol claimed, picks the stored ship it may
## take (ShipLaunch.choose_craft: AccessRules, as a player's pick; hangars #46)
## and asks to launch in it (CrewOrders.launch_for_orders: the same path as a
## player's). Fails until it can (no free bay yet, no orders, no ship it may take).


func _generate_name() -> String:
	return "LaunchForObjective"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	if galaxy == null:
		return FAILURE
	var carrier := character.current_ship
	var craft := ShipLaunch.choose_craft(carrier, character) if carrier else 0
	return SUCCESS if CrewOrders.launch_for_orders(character, galaxy, craft) == "" else FAILURE
