@tool
extends CharacterAction
## Commander: sends a cargo shuttle out when one is free and a run pays
## (CargoDesk.think). Looks every [member think_ticks]: prices move slowly, and
## one at a time spreads the launches from a station with a single bay.

@export var think_ticks := 600


func _generate_name() -> String:
	return "SendCargoRuns"


func _tick(_delta: float) -> Status:
	if not look_due(think_ticks):
		return SUCCESS
	var ship := get_ship()
	var desk := ship.get_component(CargoDesk) as CargoDesk if ship else null
	var galaxy := get_galaxy()
	if desk and galaxy:
		desk.think(galaxy)
	return SUCCESS  # Always: on to the 1 s wait.
