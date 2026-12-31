class_name EscortCommands
extends RefCounted
## Debug console command (LimboConsole, the ` key) that has a ship escorted, for
## testing: station commanders send escorts themselves (CommanderEscort). The server decides, so it works only
## where the world is hosted (as CargoCommands).

const FIGHTERS := 2

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Adds the command to the console (once per run: entry.gd).
func register() -> void:
	LimboConsole.register_command(npc_escort, "npc_escort",
			"Have a ship escorted by its station's fighters: <ship or its pilot> [station] (host only)")


## Two fighters escort the small ship out flying whose name, or whose pilot's name (with its title or without),
## begins with [param who], from the station or carrier whose name begins with
## [param from]; left out: the one its pilot flies for. Pilots on patrol are taken off
## it when no others are free: the host asked. False when refused.
func npc_escort(who: String, from := "") -> bool:
	if not _galaxy.multiplayer.is_server():
		return _say("Only the host can give NPCs orders", true)
	var charge: Ship = null
	for ship in _ships():
		if not (ship.is_station or ship.is_capital) and (_begins(ship.name, who) \
				or ship.get_crew().any(func(c: Character) -> bool: return _begins(c.name, who) or _begins(c.titled_name(), who))):
			charge = ship
			break
	if charge == null:
		return _say("No small ship out flying called " + who, true)
	if EscortDuty.order_for(_galaxy, charge.ship_id):
		return _say(charge.name + " has an escort", true)
	var homes := charge.get_crew().map(func(c: Character) -> int: return c.wing_carrier_id)
	var home: Ship = null
	for ship in _ships():
		if (ship.is_station or ship.is_capital) and (_begins(ship.name, from) if from else ship.ship_id in homes):
			home = ship
			break
	if home == null:
		return _say("No station " + from if from else "Its pilot flies for no station: name one", true)
	if System.find_for(home) != System.find_for(charge):
		return _say("%s is in another system" % home.name, true)
	var pilots := EscortDuty.pilots_for(_galaxy, home, FIGHTERS + 1, true).filter(
			func(c: Character) -> bool: return c.current_ship != charge)
	var order := EscortDuty.post(_galaxy, 0, home, charge, pilots.slice(0, FIGHTERS))
	if order == null:
		return _say("%s has no fighter pilot free" % home.name, true)
	return _say("%s: %s (%s)" % [home.name, order.description, order], false)


func _ships() -> Array[Ship]:
	var out: Array[Ship] = []
	for system in _galaxy.zones.systems():
		out.append_array(system.get_ships().filter(func(s: Ship) -> bool: return not s.is_queued_for_deletion()))
	return out


func _begins(title: String, beginning: String) -> bool:
	return title.to_lower().begins_with(beginning.to_lower())


func _say(text: String, problem: bool) -> bool:
	if problem:
		LimboConsole.warn(text)
	else:
		LimboConsole.info(text)
	return not problem
