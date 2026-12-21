class_name FreezeGuard
extends Node
## Server: no tick is ever skipped, however long the machine froze (a stalled
## disk, a suspended computer). Left alone, netfox takes a gap over its stall
## threshold (1 s) for a pause and counts its tick on from the clock: stations
## on rails, placed by the tick, moved on and ships didn't (2.5 s took the
## Hyperion 6.9 km from Babylon 5, 2026-12-20).
##
## Up to CATCH_UP_SECONDS the missed ticks are run, netfox's 8 at a time as for
## any short hitch, so players' clocks stay right. A pilot still sees a jolt:
## most ticks run before their inputs from meanwhile are read (the last one
## holds), and only half a second of those is kept (InputChannel.MAX_QUEUE).
## After longer the world goes on from the tick it stopped at: too many to run,
## and the players have timed out (network.gd, 6 s), so no clock is ahead.
##
## A child of Galaxy. Clients keep netfox's own way: they skip to the server's time.

const CATCH_UP_SECONDS := 10.0
## A longer gap than this is a freeze: netfox's own stall threshold.
const FREEZE_SECONDS := 1.0


func _init() -> void:
	name = "FreezeGuard"
	process_physics_priority = -1000  # Before NetworkTime's loop, which would see the gap.


func _exit_tree() -> void:
	_let_netfox_skip(true)


func _physics_process(_delta: float) -> void:
	check()


## Before netfox's loop: sees to it that a gap since its last one skips nothing.
func check() -> void:
	var server := multiplayer.has_multiplayer_peer() and multiplayer.is_server()
	_let_netfox_skip(not server)
	if not server or not NetworkTime.is_initial_sync_done():
		return
	var clock: NetworkClocks.SteppingClock = NetworkTime._clock
	var gap := clock.get_raw_time() - clock.last_step
	if gap > CATCH_UP_SECONDS:
		WorldClock.set_clocks((NetworkTime.tick + 0.5) * NetworkTime.ticktime)
		Log.log(["The server froze for ", roundi(gap), " s: the world goes on from where it stopped"],
				Log.MessageType.WARNING)
	elif gap > FREEZE_SECONDS:
		# netfox keeps its clock level by running it up to 1.25 times as fast, and
		# would count the whole gap at that speed: ticks past the server's time.
		NetworkTime._clock_stretch_factor = 1.0


func _let_netfox_skip(yes: bool) -> void:
	NetworkTime._stall_threshold = ProjectSettings.get_setting(&"netfox/time/stall_threshold", 1.0) if yes else INF
