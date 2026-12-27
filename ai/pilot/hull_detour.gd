class_name HullDetour
extends RefCounted
## An NPC pilot's way round the big hull or vortex in front of it (HullAvoidance), kept
## between looks. One per AiPilot: its route, its fights and its place beside a ship share
## it, and each change of what it flies to looks again at once.

## How often a pilot looks for a big hull in its way, in ticks (half a second).
const LOOK_TICKS := 30

## Ticks from one steering to the next (AiPilot.steer sets it).
var ticks := 1

var _way_round := {}  # HullAvoidance.way_round's last answer.
var _look_in := 0  # Ticks until it looks again.


## Another way to fly: look at once for hulls in it.
func look_again() -> void:
	_look_in = 0


## Whether nothing was in the way when it last looked.
func is_clear() -> bool:
	return _way_round.is_empty()


## Whether it is told to wait at the corner (what it flies to is in or close to a vortex).
func waits() -> bool:
	return _way_round.get("stop", false)


## Where [param ship] is to head to get past a big hull or a vortex in the way to
## [param target], or Vector3.INF when the way is clear. Looked for every LOOK_TICKS; the
## corner is kept in the hull's frame and moves with it. [param line_only]: the line
## there is enough, with no room beside it (a fight: it can shoot along it).
func corner(ship: Ship, target: Vector3, line_only := false) -> Vector3:
	_look_in -= ticks
	if _look_in <= 0:
		_look_in = LOOK_TICKS
		var system := System.find_for(ship)
		_way_round = system.hull_avoidance.way_round(ship, target, line_only) if system else {}
	if _way_round.is_empty() or not is_instance_valid(_way_round.hull):
		return Vector3.INF
	var hull: SpaceObject = _way_round.hull
	if not hull.is_inside_tree() or System.find_for(hull) != System.find_for(ship):
		return Vector3.INF  # It left, or the pilot did.
	return hull.global_transform * (_way_round.corner as Vector3)


## Round the hull: to the corner [param at] (corner) at up to [param cruise] m/s without
## stopping there (unless told to wait there), keeping up with the hull.
func steer(ship: Ship, at: Vector3, cruise: float) -> Array[Vector3]:
	var to_corner := at - ship.global_position
	var distance := to_corner.length()
	var brake := Steering.planned_brake(Steering.accelerations(ship))
	var end_speed := Steering.CRUISE_SPEED * 0.5
	var speed := minf(cruise, sqrt(end_speed * end_speed + 2.0 * brake * distance))
	if waits():
		speed = Steering.closing_speed(distance, brake)
	var hull: SpaceObject = _way_round.hull
	var hull_velocity := (hull as Ship).motion_velocity() if hull is Ship \
			else OrbitRails.velocity_of(hull, NetworkTime.tick)
	var wanted := hull_velocity + to_corner / maxf(distance, 0.01) * speed
	return Steering.toward(ship, wanted - ship.linear_velocity, to_corner)
