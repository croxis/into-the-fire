class_name TimedEffect
extends SpaceObjectComponent
## Something that opens and closes on the server's clock, shown the same on
## every machine: a jump drive's flashes, a jump point's vortex. The server
## decides; every machine shows the effect from the tick the change started
## (Galaxy.shown_tick, as Babylon 5's launch arms do), so a client that comes
## to know the object late sees it as it is now, not the opening again.
##
## How long opening and closing take is the component's: [member open_seconds]
## and [member close_seconds], on the server and every client alike. The look
## and sound are the effect's: an AnimationPlayer with "open" and "close", each
## played stretched or squeezed to fit those times. A look never changes the
## timing (owner, 2026-12-05: the vortex style is each client's own choice, so
## a look's animation length must not decide when ships may jump or die).
##
## The server runs ahead of what clients see: they draw at Galaxy.shown_tick,
## about 100 ms behind (SnapshotClock.DELAY_TICKS), so is_open() is true on the
## server that long before a client sees it fully open. Anything that acts on
## it should allow for it.
##
## Sounds in the effect that its "open" animation starts at its beginning (an
## AudioStreamPlayer's playing key at 0) are joined where they would be by
## now, loop included: one arriving late hears the loop, not the opening.

enum Target { CLOSED, OPEN }

## The effect's AnimationPlayer.
@export var effect: NodePath
## Seconds opening takes (gameplay: [method is_open]).
@export var open_seconds := 0.0
## Seconds closing takes (gameplay: [method is_closed]).
@export var close_seconds := 0.0

## What it is opening to or closing to.
var target := Target.CLOSED
## The server tick the last open or close started; -1 if it has never opened.
var since_tick := -1

## Shown later than this after it started, sounds are joined part way in.
const LATE_SECONDS := 0.1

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


## How many ticks [param animation] ("open" or "close") takes.
func ticks_for(animation: StringName) -> int:
	return ceili(seconds_for(animation) / NetworkTime.ticktime)


## How many seconds [param animation] ("open" or "close") takes.
func seconds_for(animation: StringName) -> float:
	return open_seconds if animation == &"open" else close_seconds


## Shows the effect with the AnimationPlayer at [param path] from now on (empty:
## none), from where it is now: a client's VortexStyle, made after it spawned.
func show_effect(path: NodePath) -> void:
	effect = path
	_shown = []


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
	var elapsed := (tick - since_tick) * NetworkTime.ticktime
	# Fitted to the component's time: speed = animation seconds per real second.
	var seconds := seconds_for(animation)
	var speed := length / seconds if seconds > 0.0 else 1.0
	player.play(animation, -1, speed)
	player.seek(clampf(elapsed * speed, 0.0, length), true)
	if animation == &"open" and elapsed > LATE_SECONDS:
		_join_sounds(player, elapsed)


## Where [param stream] is [param seconds] after it started: within its loop
## once past its end, or -1 if it doesn't loop and is over.
static func stream_position(stream: AudioStream, seconds: float) -> float:
	var length := stream.get_length()
	if seconds < length:
		return seconds
	var begin := 0.0
	var end := length
	var wav := stream as AudioStreamWAV
	if wav:
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED or wav.mix_rate <= 0:
			return -1.0
		begin = float(wav.loop_begin) / wav.mix_rate
		if wav.loop_end > 0:
			end = float(wav.loop_end) / wav.mix_rate
	elif stream is AudioStreamOggVorbis or stream is AudioStreamMP3:
		if not stream.loop:
			return -1.0
		begin = stream.loop_offset
	else:
		return -1.0
	if end <= begin:
		return -1.0
	return begin + fmod(seconds - begin, end - begin)


## Restarts the effect's playing sounds [param elapsed] seconds in.
func _join_sounds(player: AnimationPlayer, elapsed: float) -> void:
	var root := player.get_node_or_null(player.root_node)
	if root == null:
		return
	for node in root.find_children("*", "", true, false):
		if not (node is AudioStreamPlayer3D or node is AudioStreamPlayer) or not node.playing or node.stream == null:
			continue
		var at := stream_position(node.stream, elapsed)
		if at < 0.0:
			node.stop()
		else:
			node.play(at)


func _player() -> AnimationPlayer:
	return get_node_or_null(effect) as AnimationPlayer if not effect.is_empty() else null
