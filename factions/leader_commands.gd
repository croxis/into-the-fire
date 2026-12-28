class_name LeaderCommands
extends RefCounted
## The host's console command (LimboConsole, the ` key) that appoints a faction's leader
## (FactionLeaders, #102). Only where the world is hosted: a joined player's console refuses.
## A dedicated server has no console: its Discord bot's admins have the same command.

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Adds the command to the console (once per run: entry.gd).
func register() -> void:
	LimboConsole.register_command(faction_leader, "faction_leader",
			"Make a player a faction's leader: faction_leader \"Interplanetary Expeditions\" Anna."
			+ " Without a player: who leads it (host only)")


func faction_leader(faction: String, player := "") -> void:
	if not _galaxy.multiplayer.is_server():
		LimboConsole.warn("Only the host can appoint a faction's leader")
	else:
		LimboConsole.info(FactionLeaders.appoint(_galaxy, faction, player))
