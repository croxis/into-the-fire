extends Node3D
## A carrier's launch bays (Bay1, Bay2, ...: Area3Ds under this node): the
## Hyperion's three, a trade station's one.
##
## Follows the launch contract Ship.crew.request_launch expects (see also Babylon 5's
## spawner): find_free_spawner() returns [launch_point, position], or [] when no
## bay is free. Here the launch point is this node, and spawn_ship() launches the
## fighter from the bay that was found.

## A closed hangar launches nothing (for damage or lockdowns later).
@export var bays_closed := false
## How fast a ship leaves its bay, relative to the carrier, in m/s (owner, 2026-12-27).
@export var launch_speed := 10.0

var bay: int = 1  # The bay to try first next time, so launches take turns.
var _launch_bay: Area3D  # The bay find_free_spawner() picked for spawn_ship().


## [param allowed] (bay -> bool, DeckControl.may_launch_from) may rule out a
## bay held for a ship docking or cooling down.
func find_free_spawner(allowed := Callable()) -> Array:
	if bays_closed:
		return []
	# Try each bay once. When all are busy, say so instead of looping forever.
	var count := find_children("Bay*", "Area3D", false).size()
	for _i in count:
		var candidate: Area3D = get_node("Bay" + str(bay))
		bay = bay % count + 1
		if candidate.get_overlapping_bodies().all(_is_ours) and (not allowed.is_valid() or allowed.call(candidate)):
			_launch_bay = candidate
			return [self, candidate.global_position]
	return []


## Whether [param body] is part of the carrier: hull at the bay's edge isn't a
## ship in the way.
func _is_ours(body: Node) -> bool:
	return body == get_parent() or get_parent().is_ancestor_of(body)


## Launches [param ship] from the bay found last, facing out of it (_way_out) and moving
## that way at launch_speed, on top of the carrier's velocity.
func spawn_ship(ship: Ship) -> void:
	var carrier := get_parent() as RigidBody3D
	var at := _launch_bay.global_position if _launch_bay else global_position
	# The carrier's facing, not this node's: the spawner is turned with the
	# model's bays (2026-11-29), and the carrier's own -Z is its forward.
	var facing := (carrier.global_basis if carrier else global_basis).orthonormalized()
	facing *= Basis.looking_at(_way_out(facing))
	# Placed in Jolt at once: a launch on a tick (the deck's queue, NPC orders) is
	# stepped before the next physics frame, which would put it back where it
	# entered the zone (its origin).
	ship.place(Transform3D(facing, at))
	if carrier:
		# Its motion: on rails a kinematic carrier's own velocity reads zero.
		ship.linear_velocity = (carrier as Ship).motion_velocity() if carrier is Ship else carrier.linear_velocity
	ship.linear_velocity -= facing.z * launch_speed
	if carrier is Ship and _launch_bay:
		(carrier as Ship).deck.mark_used(_launch_bay)  # Busy now; it rests once the ship is clear.


## The way out of the bay found last, level, in the carrier's axes ([param carrier_axes]):
## to its approach point (BayApproach), else ahead. The Hyperion's bays open to its sides:
## facing its bow, a fighter had a wall 9 m ahead and wedged there (2026-12-27).
func _way_out(carrier_axes: Basis) -> Vector3:
	for marker: Marker3D in _launch_bay.find_children("Approach*", "Marker3D") if _launch_bay else []:
		var way := carrier_axes.inverse() * (marker.global_position - _launch_bay.global_position)
		way.y = 0.0
		if way.length() > 1.0:
			return way.normalized()
	return Vector3.FORWARD
