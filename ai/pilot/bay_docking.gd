class_name BayDocking
extends Manoeuvre
## Into a carrier's bay (AiPilot.dock): to its approach point, stop there, then slowly
## in along the centre line. DockingPolicy takes the ship in once it is inside and slow.
## This only flies the stage it is in: the docking tree's tasks (ai/trees/dock.tres:
## FlyToBay, StopAtBay, DockIn) say when the next one starts.

enum Stage { APPROACH, STOP, IN }

## The last leg in is flown no faster than this relative to the carrier (m/s;
## DockingPolicy allows 30).
const SPEED := 15.0
## At the approach point it stops, and goes in once this slow (m/s).
const LINED_UP := 5.0
## On the way in, how many times steeper than straight for the bay it closes on the
## centre line: on it well before the bay's edge (a trade station's bay leaves a cargo
## shuttle 6 m above and below).
const LINE_GAIN := 3.0

var stage := Stage.APPROACH

var _carrier: FlightAnchor
var _approach: Vector3  # In the carrier's frame, as _bay.
var _bay: Vector3
var _detour: HullDetour  # The pilot's.


## Into [param into] by [param way] (BayApproach.to).
func _init(into: Ship, way: Array[Vector3], detour: HullDetour) -> void:
	_carrier = FlightAnchor.new(into)
	var to_local := _carrier.frame.affine_inverse()
	_approach = to_local * way[0]
	_bay = to_local * way[1]
	_detour = detour


func target() -> Vector3:
	return _carrier.refresh() * (_bay if stage == Stage.IN else _approach)


## The carrier, or null once it is gone.
func carrier() -> Ship:
	return _carrier.node() as Ship


## Whether [param ship] is at the approach point. A waiting ship is cleared from beside
## it: it goes to the point itself first, not slantwise to the bay.
func is_at_approach(ship: Ship) -> bool:
	return ship.global_position.distance_to(_carrier.refresh() * _approach) < AiPilot.HOLD_RADIUS


## Whether [param ship] is slow enough to go in from where it stopped.
func is_lined_up(ship: Ship) -> bool:
	return (ship.linear_velocity - _carrier.velocity(ship)).length() <= LINED_UP


func steer(ship: Ship) -> Array[Vector3]:
	var to_target := target() - ship.global_position  # Brings the carrier's frame up to date too.
	match stage:
		Stage.STOP:
			return _stop(ship)
		Stage.IN:
			return _go_in(ship, to_target)
	return _fly_to_approach(ship, to_target)


## To the approach point, to stop there: passing it at speed, a ship that turns slowly or
## has weak side jets circled it for good.
func _fly_to_approach(ship: Ship, to_point: Vector3) -> Array[Vector3]:
	# A station or capital ship in the way: round it first.
	var detour := _detour.corner(ship, target())
	if detour.is_finite():
		return _detour.steer(ship, detour, Steering.CRUISE_SPEED)
	var a := Steering.accelerations(ship)
	var distance := to_point.length()
	var speed := minf(Steering.CRUISE_SPEED, Steering.near_station_speed(distance, Steering.planned_brake(a), a))
	speed = minf(speed, distance * Steering.APPROACH_RATE)
	var wanted := to_point.normalized() * speed + _carrier.velocity(ship)
	return Steering.toward(ship, wanted - ship.linear_velocity, to_point)


## Stop at the approach point, wherever near it that is, nose the way in when
## slow. Not back onto the point: a ship that turns slowly swung to and fro across it.
func _stop(ship: Ship) -> Array[Vector3]:
	return Steering.toward(ship, _carrier.velocity(ship) - ship.linear_velocity, _way_in())


## From the approach point into the bay, [param to_bay] away, slowly, along the
## centre line. All the way in: Babylon 5's bay is only 2.8 m deep along the way.
func _go_in(ship: Ship, to_bay: Vector3) -> Array[Vector3]:
	var a := Steering.accelerations(ship)
	var inward := _way_in()
	var along := to_bay.dot(inward)
	var to_line := to_bay - inward * along
	var speed := minf(SPEED, to_bay.length() * Steering.APPROACH_RATE)
	var sideways := (to_line * LINE_GAIN * speed / maxf(absf(along), 1.0)).limit_length(speed)
	var wanted := inward * speed * signf(along) + sideways + _carrier.velocity(ship)
	var change := wanted - ship.linear_velocity
	var to_local := ship.global_basis.orthonormalized().transposed()
	# Nose the way in, its jets correct the rest. Without side jets it has to turn its main
	# engines on even a small drift.
	var aim := inward
	if minf(a.lateral, a.vertical) <= 0.0 and change.length() > Steering.JETLESS_DRIFT:
		aim = change
	return [Steering.throttle_toward(to_local * change, a, Steering.HOLD_RESPONSE),
			Steering.turn_toward(ship, to_local, Vector3.ZERO, aim)]


## The direction from the approach point to the bay, system space.
func _way_in() -> Vector3:
	return (_carrier.frame.basis * (_bay - _approach)).normalized()
