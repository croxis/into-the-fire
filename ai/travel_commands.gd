class_name TravelCommands
extends RefCounted
## Debug console command (LimboConsole, the ` key) for testing NPC travel:
## gives a ship's NPC pilot a TRAVEL order. The server decides, so it works only
## where the world is hosted (a dedicated server's console, or --testserver).

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Adds the command to the console (once per run: entry.gd).
func register() -> void:
	LimboConsole.register_command(npc_travel, "npc_travel",
			"Order the NPC flying a ship to travel to a system <ship> <system> (host only)")


## Assigns the NPC at the helm of the ship named [param ship_name] a TRAVEL
## order to the system named [param system_name]. False when refused.
func npc_travel(ship_name: String, system_name: String) -> bool:
	if not _galaxy.multiplayer.is_server():
		return _say("Only the host can give NPCs orders", true)
	if _galaxy.zones.get_system(system_name) == null:
		return _say("No system " + system_name, true)
	var pilot := _npc_pilot(ship_name)
	if pilot == null:
		return _say("No ship %s with an NPC at its helm" % ship_name, true)
	var order := _galaxy.state.objectives.assign(Objective.Type.TRAVEL, 0, pilot.pilot_id,
			pilot.faction.faction_id if pilot.faction else FactionRegistry.NO_FACTION,
			{"destination": system_name}, "Travel to " + system_name)
	_say("%s (%s) ordered to travel to %s (%s)" % [pilot.titled_name(), ship_name, system_name, order], false)
	return true


func _npc_pilot(ship_name: String) -> Character:
	for system in _galaxy.zones.systems():
		for ship in system.get_ships():
			if String(ship.name) != ship_name or ship.is_queued_for_deletion():
				continue
			for c in ship.get_crew():
				if not c.is_player() and NpcTravel.can_travel(c):
					return c
	return null


func _say(text: String, problem: bool) -> bool:
	if problem:
		LimboConsole.warn(text)
	else:
		LimboConsole.info(text)
	return not problem
