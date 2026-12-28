class_name EmptyPause
extends Node
## Dedicated server: the world stands still while no player is connected
## (--pause-when-empty, on by default; owner 2026-12-13). Nothing moves, fights
## or counts down, and it goes on from the same tick when someone joins.
##
## Pauses the whole scene tree: that stops netfox's ticks, and with them ships,
## physics and waves, and the AI's and animations' own frames. Logins still
## work, as the engine polls the network while paused.

## Set by entry from the command line. Off for a test run, a host who plays, and unit tests.
var enabled := false

## The world paused because nobody is connected.
signal world_paused

var _galaxy: Galaxy
var _paused := false


func _init(galaxy: Galaxy) -> void:
	name = "EmptyPause"
	_galaxy = galaxy
	process_mode = Node.PROCESS_MODE_ALWAYS


func _exit_tree() -> void:
	resume()


func _process(_delta: float) -> void:
	if enabled and not _paused and multiplayer.is_server() and should_pause(multiplayer.get_peers().size()):
		pause()


## Whether the world should stand still with [param players] connected. Not
## before it is built, nor while one is being restarted: that takes frames.
func should_pause(players: int) -> bool:
	return enabled and players == 0 and _galaxy.has_world() and not _galaxy.listen_host \
			and Content.ships_ready()  # It loads a ship a frame; the first player would wait for the rest.


func pause() -> void:
	if _paused:
		return
	_paused = true
	get_tree().paused = true
	Log.log(["Nobody is connected: the world is paused"], Log.MessageType.INFO)
	world_paused.emit()


## Galaxy calls this as a player connects, before telling them of the world.
func resume() -> void:
	if not _paused:
		return
	_paused = false
	WorldClock.set_clocks((NetworkTime.tick + 0.5) * NetworkTime.ticktime)  # The tick we stopped at.
	get_tree().paused = false
	# Told of the unpause, netfox would count its tick anew from the clock, set just
	# above: one on by its next loop, about half the time, and that tick never run.
	NetworkTime._was_paused = false
	Log.log(["A player connected: the world goes on"], Log.MessageType.INFO)

