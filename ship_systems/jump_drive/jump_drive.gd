class_name JumpDrive
extends SpaceObjectComponent
## Opens and closes a jump point: a jump gate's, or a capital ship's own jump
## engine (owner, 2026-12-03). The server decides; every machine shows the
## effect from the tick the change started (Galaxy.shown_tick, as Babylon 5's
## launch arms do), so a client that comes to know the object late sees the
## jump point as it is now, not the opening again.
##
## The look and sound are the effect's: an AnimationPlayer with "open" and
## "close" (a gate's and a ship's differ). Their lengths are how long opening
## and closing take, on the server too.
##
## The server runs ahead of what clients see: they draw at Galaxy.shown_tick,
## about 100 ms behind (SnapshotClock.DELAY_TICKS), so is_open() is true on the
## server that long before a client sees the vortex fully open. Anything that
## jumps through should allow for it.

enum Target { CLOSED, OPEN }

## The effect's AnimationPlayer.
@export var effect: NodePath

## What it is opening to or closing to.
var target := Target.CLOSED
## The server tick the last open or close started; -1 if it has never opened.
var since_tick := -1

var _shown: Array = []  # [target, since_tick] the effect last started showing.


func _process(_delta: float) -> void:
	if since_tick >= 0:
		update_to(Galaxy.shown_tick(self))


## Server: starts opening at [param tick]. False if it is open or opening.
func open(tick: int = NetworkTime.tick) -> bool:
	if target == Target.OPEN:
		return false
	target = Target.OPEN
	since_tick = tick
	return true


## Server: starts closing at [param tick]. False if it is closed or closing.
func close(tick: int = NetworkTime.tick) -> bool:
	if target == Target.CLOSED:
		return false
	target = Target.CLOSED
	since_tick = tick
	return true


## Whether it is fully open at [param tick] (ships may jump through).
func is_open(tick: float) -> bool:
	return target == Target.OPEN and tick >= since_tick + ticks_for(&"open")


## Whether it is fully closed at [param tick].
func is_closed(tick: float) -> bool:
	return target == Target.CLOSED and (since_tick < 0 or tick >= since_tick + ticks_for(&"close"))


## How many ticks the effect's [param animation] takes; 0 without one.
func ticks_for(animation: StringName) -> int:
	var player := _player()
	if player == null or not player.has_animation(animation):
		return 0
	return ceili(player.get_animation(animation).length / NetworkTime.ticktime)


func get_state() -> Variant:
	return [target, since_tick]


func apply_state(state: Variant) -> void:
	if state is Array and state.size() == 2:
		target = state[0]
		since_tick = state[1]


## Shows the effect as it is at [param tick] (fractional). Starts the animation
## part way in when it began earlier (arriving late), then leaves it to play.
func update_to(tick: float) -> void:
	if since_tick < 0 or tick < since_tick:
		return
	var now := [target, since_tick]
	if now == _shown:
		return
	var player := _player()
	if player == null:
		return
	_shown = now
	var animation := &"open" if target == Target.OPEN else &"close"
	if not player.has_animation(animation):
		return
	var length := player.get_animation(animation).length
	player.play(animation)
	player.seek(clampf((tick - since_tick) * NetworkTime.ticktime, 0.0, length), true)


func _player() -> AnimationPlayer:
	return get_node_or_null(effect) as AnimationPlayer if not effect.is_empty() else null
