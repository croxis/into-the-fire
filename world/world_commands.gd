class_name WorldCommands
extends RefCounted
## Debug console commands (LimboConsole, the ` key) for how a game goes, for
## playtests: lose it now, to see the end screen. The server decides, so they
## work only where the world is hosted (a dedicated server's console, or a
## listen host).

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Adds the commands to the console (once per run: entry.gd).
func register() -> void:
	LimboConsole.register_command(game_over, "game_over",
			"Lose the game now: what its loss ends the game (Babylon 5 in PvE) goes to hull 0 (host only)")


## Takes the hull of every object whose loss ends the game to 0, by the same
## path as damage (SpaceObject.survives_zero_hull). False when not the host
## or nothing here ends the game.
func game_over() -> bool:
	if not _galaxy.multiplayer.is_server():
		LimboConsole.warn("Only the host can end the game")
		return false
	var lost := false
	for system in _galaxy.zones.systems():
		for o in system.get_objects():
			if o.survives_zero_hull:
				o.health = 0
				lost = true
	if not lost:
		LimboConsole.warn("Nothing here ends the game when lost (a scenario ship with loses_game)")
	return lost
