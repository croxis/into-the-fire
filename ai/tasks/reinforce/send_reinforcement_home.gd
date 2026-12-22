@tool
extends BTAction
## Reinforce: the hunt is over. With no hostile remembered there any more (or no
## gate left) the whole posting is called off, everyone sent home: its open
## slots would draw the next pilots out for nothing, commander or not. Else only
## this pilot goes home (too damaged to fight), and another may take its place.


func _generate_name() -> String:
	return "SendReinforcementHome"


func _tick(_delta: float) -> Status:
	var character := CommanderPatrol.character_of(agent)
	var galaxy := Galaxy.find_for(character) if character else null
	var order := CommanderReinforce.order_for(character, galaxy)
	if order == null:
		return FAILURE
	if CommanderReinforce.is_needed(galaxy, order):
		HyperspacePatrol.send_home(galaxy, order, character.pilot_id)
	else:
		CommanderReinforce.stand_down(galaxy, order)
	return SUCCESS
