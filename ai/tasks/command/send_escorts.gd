@tool
extends BTAction
## Commander: sends fighters with the station's cargo shuttles while its side remembers
## hostiles here (CargoDesk.send_escorts). After the patrols and reinforcements, which
## come first, and before more shuttles go.


func _generate_name() -> String:
	return "SendEscorts"


func _tick(_delta: float) -> Status:
	var commander := CommanderPatrol.character_of(agent)
	var ship := commander.current_ship if commander else null
	var desk := ship.get_component(CargoDesk) as CargoDesk if ship else null
	var galaxy := Galaxy.find_for(ship) if desk else null
	if galaxy:
		desk.send_escorts(galaxy)
	return SUCCESS  # Always: on to the next.
