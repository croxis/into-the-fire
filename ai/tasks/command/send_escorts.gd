@tool
extends CharacterAction
## Commander: sends fighters with the station's cargo shuttles while its side remembers
## hostiles here (CargoDesk.send_escorts). After the patrols and reinforcements, which
## come first, and before more shuttles go.


func _generate_name() -> String:
	return "SendEscorts"


func _tick(_delta: float) -> Status:
	var ship := get_ship()
	var desk := ship.get_component(CargoDesk) as CargoDesk if ship else null
	var galaxy := get_galaxy()
	if desk and galaxy:
		desk.send_escorts(galaxy)
	return SUCCESS  # Always: on to the next.
