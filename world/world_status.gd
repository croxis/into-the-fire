class_name WorldStatus
extends Node
## How this world's game is going, on every machine (PvE, owner 2026-12-07):
## its enemy waves (the last one sent, when the next is due, for the HUD's
## countdown) and whether the game is over ("Babylon 5 lost, wave N reached":
## the end screen). The server decides; clients get the whole status whenever
## it changes and when they join (reliable RPCs). A child of Galaxy on every
## machine, like WorldReplicator, since an RPC needs the same node path on both.
##
## Game over: an object whose hull reaching 0 loses the game (ScenarioShip.
## loses_game, SpaceObject.hull_lost) is lost. A dedicated server restarts the
## same scenario RESTART_SECONDS later (Galaxy.restart_world), clients still
## connected; a listen host chooses, from its end screen (Restart or Menu).

## A dedicated server's end screen countdown, before the world restarts.
const RESTART_SECONDS := 30.0

## The status changed (any field). On every machine.
signal changed()
## The game is over (lost). On every machine, once per world.
signal ended()

## The last wave sent (0 before the first, and in a world without waves).
var wave := 0
## The server tick the next wave is due, or -1: none coming (no waves, or the
## game is over). It comes once the gate has opened for it, so it can be late.
var next_wave_tick := -1
## The game is over.
var over := false
## What was lost (its name: "Babylon 5"), once over.
var lost := ""
## The server tick a dedicated server restarts the world at, or -1 (not over,
## or a listen host, who decides).
var restart_tick := -1

var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy
	name = "WorldStatus"


func _ready() -> void:
	NetworkTime.after_tick.connect(_after_tick)


func _exit_tree() -> void:
	if NetworkTime.after_tick.is_connected(_after_tick):
		NetworkTime.after_tick.disconnect(_after_tick)


## The status as sent to clients.
func to_data() -> Dictionary:
	return {"wave": wave, "next_wave_tick": next_wave_tick, "over": over, "lost": lost,
			"restart_tick": restart_tick}


## Sets the status from [param data] (to_data). Emits ended when this makes it over.
func apply(data: Dictionary) -> void:
	var was_over := over
	wave = int(data.get("wave", 0))
	next_wave_tick = int(data.get("next_wave_tick", -1))
	over = bool(data.get("over", false))
	lost = String(data.get("lost", ""))
	restart_tick = int(data.get("restart_tick", -1))
	changed.emit()
	if over and not was_over:
		ended.emit()


## The end screen's headline: "Babylon 5 lost".
func headline() -> String:
	return "%s lost" % lost


## The end screen's second line: "Wave 3 reached".
func detail() -> String:
	return "Wave %d reached" % wave


## Whole seconds from [param now] (a server tick) to [param tick], never below
## 0: a HUD countdown.
static func seconds_until(tick: int, now: float) -> int:
	return maxi(0, ceili((tick - now) * NetworkTime.ticktime))


## Server: the waves now (WaveDirector, each tick). Sent only when changed.
func set_waves(new_wave: int, new_next_tick: int) -> void:
	if over or (new_wave == wave and new_next_tick == next_wave_tick):
		return
	wave = new_wave
	next_wave_tick = new_next_tick
	_publish()


## Server: [param object]'s hull reached 0 and its loss ends the game
## (SpaceObject.hull_lost, connected for every object in a Galaxy).
func object_lost(object: SpaceObject) -> void:
	lose(String(object.name))


## Server: the game is lost: [param what] ("Babylon 5") is gone. Once. A
## dedicated server (no player of its own) restarts RESTART_SECONDS later.
func lose(what: String) -> void:
	if over or not _is_server():
		return
	Log.log(["Game over: ", what, " lost, wave ", wave, " reached"], Log.MessageType.INFO)
	over = true
	lost = what
	next_wave_tick = -1
	if not _galaxy.listen_host:
		restart_tick = NetworkTime.tick + roundi(RESTART_SECONDS / NetworkTime.ticktime)
	_publish()
	ended.emit()


## Back to the start: a new world (Galaxy.restart_world). Clients are sent it.
func reset() -> void:
	wave = 0
	next_wave_tick = -1
	over = false
	lost = ""
	restart_tick = -1
	if _is_server():
		_publish()
	else:
		changed.emit()


## Server: tells [param peer] (just joined) how the game is going.
func send_to(peer: int) -> void:
	_receive.rpc_id(peer, to_data())


## Server, each tick: a dedicated server's restart, when its countdown is over.
func server_tick(tick: int) -> void:
	if over and restart_tick >= 0 and tick >= restart_tick:
		restart_tick = -1  # Once: the restart takes a few frames (Galaxy.end_world).
		if not _galaxy.restart_world():
			Log.log(["The world could not restart; the lost one stays"], Log.MessageType.ERROR)


func _after_tick(_dt: float, tick: int) -> void:
	if _is_server():
		server_tick(tick)


func _publish() -> void:
	changed.emit()
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_receive.rpc(to_data())


func _is_server() -> bool:
	return not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


## "authority": only the server may send it.
@rpc("authority", "call_remote", "reliable")
func _receive(data: Dictionary) -> void:
	apply(data)
