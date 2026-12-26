class_name VortexTimeline
extends TimedEffect
## A jump point's vortex opening and collapsing (its effect: the vortex
## growing and shrinking). It stays open until its maker closes it, and fails
## (collapses) if its maker is destroyed (owner, 2026-12-03). Once closed, the
## server removes the jump point; clients see it despawn. Ships inside it while
## it collapses are destroyed (VortexHazard).

var _maker: WeakRef


func _ready() -> void:
	if multiplayer.is_server():
		NetworkTime.on_tick.connect(_on_tick)


func _on_tick(_delta: float, tick: int) -> void:
	server_tick(tick)


## Server: [param maker] (a gate or a ship's jump drive) opened this one; it
## collapses if the maker is destroyed.
func bind_maker(maker: SpaceObject) -> void:
	_maker = weakref(maker)
	maker.destroyed.connect(_on_maker_destroyed)


## The object that opened it, or null (none, or gone).
func maker() -> SpaceObject:
	return _maker.get_ref() as SpaceObject if _maker else null


func _on_maker_destroyed(_object: SpaceObject) -> void:
	close()


## Server, each tick: once it has finished closing, the jump point goes.
func server_tick(tick: int) -> void:
	if since_tick >= 0 and target == Target.CLOSED and is_closed(tick) and object \
			and not object.is_queued_for_deletion():
		Log.log(["Jump point ", object.name, " closed"], Log.MessageType.INFO)
		object.leave()  # Not a bare queue_free: its faction would list it for good.
