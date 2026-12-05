class_name JumpVortex
extends SpaceObjectComponent
## Which way a jump point goes (owner, 2026-12-04). An ENTRY vortex is yellow,
## its swirl turning inward, and takes ships into hyperspace (what a jump gate
## opens). An EXIT vortex is blue and is where ships come out of hyperspace into
## normal space; nobody enters hyperspace through it (VortexHazard). Both
## destroy a ship that touches their wall.
##
## Sent to clients in component_state, so a late joiner sees the right colour.

enum Direction { ENTRY, EXIT }

## The vortex mesh whose surface 0 shows the direction's look.
@export var mesh: NodePath = ^"../Vortex"
## Yellow, swirling inward.
@export var entry_material: Material
## Blue, swirling outward.
@export var exit_material: Material

## Which way it goes; the server sets it before the jump point spawns.
@export var direction := Direction.ENTRY:
	set(value):
		direction = value
		if is_node_ready():
			_show()


func _ready() -> void:
	_show()


func is_entry() -> bool:
	return direction == Direction.ENTRY


func is_exit() -> bool:
	return direction == Direction.EXIT


func get_state() -> Variant:
	return direction


func apply_state(state: Variant) -> void:
	direction = state as Direction


func _show() -> void:
	var m := get_node_or_null(mesh) as MeshInstance3D
	if m:
		m.set_surface_override_material(0, entry_material if is_entry() else exit_material)
