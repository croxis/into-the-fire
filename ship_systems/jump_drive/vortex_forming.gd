class_name VortexForming
extends SpaceObjectComponent
## Shows the player's vortex style forming at a jump drive's mouth while the
## drive opens, before its vortex appears (owner, 2026-12-05: Crusade's crackling
## ring plays during the gate's pylon flashes; the gate itself looks the same
## for every style). Drawing machines only: a dedicated server makes none.
## Babylon 5's style has no ring, so with it this shows nothing.
##
## From the drive's state alone (open since a tick, going a direction), so a
## client that comes to know the gate part way through sees the ring as it is
## by then.

## The JumpDrive whose opening it shows.
@export var drive: NodePath = ^"../JumpDrive"

var _ring_scene: PackedScene
var _ring: VortexRing


func _ready() -> void:
	var draws := DisplayServer.get_name() != "headless"
	set_process(draws)
	if draws:
		use_ring(VortexVisual.ring_of(VortexVisual.chosen_style()))


func _process(_delta: float) -> void:
	update_to(Galaxy.shown_tick(self))


## Shows rings made from [param scene] (a VortexRing scene, or null for none).
func use_ring(scene: PackedScene) -> void:
	_ring_scene = scene
	_remove()


## The ring shown now, or null.
func current_ring() -> VortexRing:
	return _ring


## Shows the ring as it is at [param tick] (fractional): from the drive's
## opening until its vortex appears.
func update_to(tick: float) -> void:
	var d := get_node_or_null(drive) as JumpDrive
	if d == null or _ring_scene == null or not d.has_vortex() or d.target != TimedEffect.Target.OPEN \
			or d.since_tick < 0 or tick < d.since_tick or tick >= d.vortex_tick():
		_remove()
		return
	var mouth := d.get_node_or_null(d.vortex_at) as Node3D
	if mouth == null:
		_remove()
		return
	if _ring == null:
		_ring = _ring_scene.instantiate() as VortexRing
		add_child(_ring)
	_ring.global_transform = Transform3D(mouth.global_basis.orthonormalized(), mouth.global_position)
	_ring.show_direction(d.direction())
	_ring.show_at((tick - d.since_tick) * NetworkTime.ticktime, d.vortex_delay)


func _remove() -> void:
	if _ring:
		_ring.queue_free()
		_ring = null
