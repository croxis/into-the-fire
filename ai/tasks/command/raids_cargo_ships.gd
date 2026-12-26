@tool
extends CharacterCondition
## Commander: its ship is in hyperspace, and its side's doctrine sends raids from there
## (CommanderRaid.raids). The first task of the trees that decide on them: the others count on a ship and a world.

@export var capitals_only := false


func _generate_name() -> String:
	return "RaidsCargoShips" + (" (capital ship)" if capitals_only else "")


func _tick(_delta: float) -> Status:
	var ship := get_ship()
	var galaxy := get_galaxy()
	if ship == null or galaxy == null or (capitals_only and not ship.is_capital):
		return FAILURE
	return SUCCESS if CommanderRaid.raids(galaxy, ship) else FAILURE
