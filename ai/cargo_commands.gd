class_name CargoCommands
extends RefCounted
## Debug console command (LimboConsole, the ` key) that sends one of a station's
## NPC pilots on a CARGO_RUN, until a commander picks runs itself. The server
## decides, so it works only where the world is hosted (as TravelCommands).

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Adds the command to the console (once per run: entry.gd).
func register() -> void:
	LimboConsole.register_command(npc_cargo, "npc_cargo",
			"Send a station's shuttle to sell a good at another, or fetch it: <home> <other> <good> <units> [fetch] (host only)")


## A free pilot of the station whose name begins with [param home_name] carries
## [param units] of [param good] (its ID; "b5:" may be left out) to the one whose name
## begins with [param other_name], or with [param how] "fetch" from there. False when refused.
func npc_cargo(home_name: String, other_name: String, good: String, units: int, how := "") -> bool:
	if not _galaxy.multiplayer.is_server():
		return _say("Only the host can give NPCs orders", true)
	if how != "" and how != "fetch":
		return _say("The last word can only be: fetch", true)
	var home := _station(home_name)
	var other := _station(other_name)
	if home == null or other == null:
		return _say("No station " + (home_name if home == null else other_name), true)
	var good_id := StringName(good if ":" in good else "b5:" + good)
	var from := other if how else home
	var to := home if how else other
	var pilot := CargoRun.free_pilot(_galaxy, home)
	var why := CargoRun.refusal(_galaxy, home, pilot, from, to, good_id, units)
	if why:
		return _say("No run: " + why, true)
	var run := CargoRun.assign(_galaxy, 0, home, pilot, from, to, good_id, units)
	return _say("%s of %s: %s (%s)" % [pilot.titled_name(), home.name, run.description, run], false)


func _station(beginning: String) -> Ship:
	for system in _galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.is_station and String(ship.name).to_lower().begins_with(beginning.to_lower()) \
					and not ship.is_queued_for_deletion():
				return ship
	return null


func _say(text: String, problem: bool) -> bool:
	if problem:
		LimboConsole.warn(text)
	else:
		LimboConsole.info(text)
	return not problem
