extends Node3D
## The Hyperion's launch bays (Bay1..Bay3, Area3Ds under this node).
##
## Follows the launch contract Ship.request_launch expects (see also Babylon 5's
## spawner): find_free_spawner() returns [launch_point, position], or [] when no
## bay is free. Here the launch point is this node, and spawn_ship() launches the
## fighter from the bay that was found.

const BAY_COUNT := 3

## A closed hangar launches nothing (for damage or lockdowns later).
@export var bays_closed := false

var bay: int = 1  # The bay to try first next time, so launches take turns.
var _launch_bay: Area3D  # The bay find_free_spawner() picked for spawn_ship().


## [param allowed] (bay -> bool, DeckControl.may_launch_from) may rule out a
## bay held for a ship docking or cooling down.
func find_free_spawner(allowed := Callable()) -> Array:
	if bays_closed:
		return []
	# Try each bay once. When all are busy, say so instead of looping forever.
	for _i in BAY_COUNT:
		var candidate: Area3D = get_node("Bay" + str(bay))
		bay = bay % BAY_COUNT + 1
		if candidate.get_overlapping_bodies().is_empty() and (not allowed.is_valid() or allowed.call(candidate)):
			_launch_bay = candidate
			return [self, candidate.global_position]
	return []


## Launches [param ship] from the bay found last. Placeholder flight: it faces
## the way the Hyperion faces and keeps the Hyperion's velocity, so the carrier
## doesn't run it over. Tune launch direction and speed here.
func spawn_ship(ship: Ship) -> void:
	var carrier := get_parent() as RigidBody3D
	var at := _launch_bay.global_position if _launch_bay else global_position
	# The carrier's facing, not this node's: the spawner is turned with the
	# model's bays (2026-11-29), and the carrier's own -Z is its forward.
	var facing := carrier.global_basis if carrier else global_basis
	# Placed in Jolt at once: a launch on a tick (the deck's queue, NPC orders) is
	# stepped before the next physics frame, which would put it back where it
	# entered the zone (its origin).
	ship.place(Transform3D(facing.orthonormalized(), at))
	if carrier:
		# Its motion: on rails a kinematic carrier's own velocity reads zero.
		ship.linear_velocity = (carrier as Ship).motion_velocity() if carrier is Ship else carrier.linear_velocity
	if carrier is Ship and _launch_bay:
		(carrier as Ship).deck.mark_used(_launch_bay)  # Busy now; it rests once the ship is clear.
