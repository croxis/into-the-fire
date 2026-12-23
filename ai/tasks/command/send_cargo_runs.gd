@tool
extends BTAction
## Commander: sends a cargo shuttle out when one is free and a run pays
## (CargoDesk.think). Looks every [member think_ticks]: prices move slowly, and
## one at a time spreads the launches from a station with a single bay.

@export var think_ticks := 600

var _next := 0


func _generate_name() -> String:
	return "SendCargoRuns"


func _tick(_delta: float) -> Status:
	var now := NetworkTime.tick
	if now < _next and _next - now <= think_ticks:  # Not after the clock was set back.
		return SUCCESS
	_next = now + think_ticks
	var commander := CommanderPatrol.character_of(agent)
	var ship := commander.current_ship if commander else null
	var desk := ship.get_component(CargoDesk) as CargoDesk if ship else null
	var galaxy := Galaxy.find_for(ship) if desk else null
	if galaxy:
		desk.think(galaxy)
	return SUCCESS  # Always: on to the 1 s wait.
