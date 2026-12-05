class_name JumpVortex
extends SpaceObjectComponent
## Which way a jump point goes (owner, 2026-12-04). An ENTRY vortex is yellow,
## its swirl turning inward, and takes ships into hyperspace (what a jump gate
## opens). An EXIT vortex is blue and is where ships come out of hyperspace into
## normal space; nobody enters hyperspace through it (VortexHazard). Both
## destroy a ship that touches their wall.
##
## Sent to clients in component_state, so a late joiner sees the right colour.
## How each direction looks is the client's VortexStyle's (VortexVisual).

enum Direction { ENTRY, EXIT }

## Its direction changed (VortexVisual shows it).
signal direction_changed(direction: Direction)

## Which way it goes; the server sets it before the jump point spawns.
@export var direction := Direction.ENTRY:
	set(value):
		var changed := value != direction
		direction = value
		if changed:
			direction_changed.emit(direction)


func is_entry() -> bool:
	return direction == Direction.ENTRY


func is_exit() -> bool:
	return direction == Direction.EXIT


func get_state() -> Variant:
	return direction


func apply_state(state: Variant) -> void:
	direction = state as Direction
