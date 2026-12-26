class_name BayLaunch
extends Node3D
## A launch point at a docking bay (hangars #47): Babylon 5's main bay, which
## its main hangar launches from (ShipStorage.launch_points). Put it where a
## launched ship appears, its -Z pointing out of the bay: the ship faces that
## way and leaves at launch_speed.
##
## The bay is a deck control lane, so launches share it with docking
## (DeckControl.may_launch_from): only when nobody is cleared for it, nothing is
## inside it and its rest is over; a launch marks it busy (mark_used), and it
## rests once the ship is clear, as after a docking.
##
## Follows the launch contract ShipLaunch expects (as the carriers' Spawners):
## find_free_spawner(allowed) returns [launch_point, position], or [] when the
## bay isn't free; spawn_ship(ship) launches the ship.
##
## Prediction: no arm holds the ship, so its pilot's client takes it as for a
## Hyperion launch, held on the server's states until PredictionClock settles
## (.claude/rules/ship-netcode.md). It leaves with the bay's own velocity: the station's (on
## rails, Babylon 5 moves 2.3 km/s) and the turn of a rotating section it is on
## (none to speak of on Babylon 5's axis), so the station doesn't run it over.

## Speed it leaves at, relative to the bay, along its nose (m/s; placeholder,
## the cobra arms' launch speed).
@export var launch_speed := 30.0
## The bay (an Area3D docking lane) this launches through. Empty: its parent.
@export var bay: Area3D


func _bay() -> Area3D:
	return bay if bay else get_parent() as Area3D


## [param allowed] (bay -> bool, DeckControl.may_launch_from) says whether the
## bay is free of docking traffic.
func find_free_spawner(allowed := Callable()) -> Array:
	var area := _bay()
	if area == null or (allowed.is_valid() and not allowed.call(area)):
		return []
	return [self, global_position]


## Launches [param ship] out of the bay. Placed in Jolt at once (Ship.place):
## a launch on a tick (the deck's queue, NPC orders) is stepped before the next
## physics frame. Position and rotation only: thrust follows the ship's scale.
func spawn_ship(ship: Ship) -> void:
	var at := Transform3D(global_basis.orthonormalized(), global_position)
	ship.place(at)
	var carrier := SpaceObject.owning(self) as Ship
	ship.linear_velocity = point_velocity(carrier, global_position) \
			- at.basis.z.normalized() * launch_speed
	if carrier and _bay():
		carrier.deck.mark_used(_bay())  # Busy now; it rests once the ship is clear.


## How fast [param point] (world space) on [param carrier] moves: the carrier's
## motion (on rails a kinematic carrier's linear_velocity reads zero), plus the
## turn of the rotating section this launch point is on, if any.
func point_velocity(carrier: Ship, point: Vector3) -> Vector3:
	var v := carrier.motion_velocity() if carrier else Vector3.ZERO
	var n := get_parent()
	while n and n != carrier:
		if n is RotatingSection:
			var section := n as RotatingSection
			var spin := section.global_basis.z.normalized() * float(section.rpm) * TAU / 60.0
			v += spin.cross(point - section.global_position)
			break
		n = n.get_parent()
	return v
