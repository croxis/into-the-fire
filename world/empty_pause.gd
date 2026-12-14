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


## Galaxy calls this as a player connects, before telling them of the world.
func resume() -> void:
	if not _paused:
		return
	_paused = false
	_set_clocks((NetworkTime.tick + 0.5) * NetworkTime.ticktime)
	get_tree().paused = false
	Log.log(["A player connected: the world goes on"], Log.MessageType.INFO)


## Puts netfox's clocks, which ran on, back to [param time]: the tick we stopped
## at (its middle, so rounding can't change it). The first is server time,
## which a client asks for once connected and netfox takes its tick from after
## a pause. The second paces the ticks, following the first: left ahead, it
## would run them at 0.8 of their speed for 5 times as long as the pause was.
func _set_clocks(time: float) -> void:
	NetworkTimeSynchronizer._clock.set_time(time)
	NetworkTime._next_tick_time += time - NetworkTime._last_process_time  # Due as it was.
	NetworkTime._last_process_time = time
	NetworkTime._clock.set_time(time)
