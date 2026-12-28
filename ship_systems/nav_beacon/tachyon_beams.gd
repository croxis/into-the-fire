class_name TachyonBeams
extends RefCounted
## The tachyon beams joining a zone's nav beacons (owner's hyperspace design,
## 2026-12-05): each beacon to its LINKS nearest, so it may have more beams
## (others' nearest); later, content may add or cut beams. Server only: each
## System has one (System.beams), empty but in hyperspace; NavBeacons fills it.
##
## A beam's signal is 1 in its middle and falls off with the square of the
## distance from it (from the segment between its beacons: past an end, from
## that beacon): 0.9 at 300 m, 0.5 at HALF_M, nothing past REACH_M (owner,
## 2026-12-13). A sensor's tachyon channel (Sensor.tachyon_sensitive, S) widens
## that sqrt(S) times, whatever the zone does to the other channels
## (SensorMedium). While a ship has any signal it detects both the beam's
## beacons (Ship.sensor_check), so fog of war shows them on its side's HUD. In a
## beacon's halo it detects those joined to it too, on a beam or not (owner,
## 2026-12-28): a gate's exit points down one beam, off the others.

## How many of its nearest each beacon is joined to.
const LINKS := 3
## How far from its middle a beam's signal is half, metres.
const HALF_M := 900.0
## How far out it can be received at all, metres.
const REACH_M := 3000.0

var _beams: Array[Array] = []  # [SpaceObject, SpaceObject]; untyped inside: one may be freed.


## Every beam, as [beacon, beacon].
func list() -> Array[Array]:
	return _beams


## Joins [param a] and [param b], once.
func link(a: SpaceObject, b: SpaceObject) -> void:
	if a != b and not joined(a, b):
		_beams.append([a, b])


func joined(a: SpaceObject, b: SpaceObject) -> bool:
	for beam in _beams:
		if (beam[0] == a and beam[1] == b) or (beam[0] == b and beam[1] == a):
			return true
	return false


## Joins each of [param beacons] to its [param k] nearest.
func connect_nearest(beacons: Array[SpaceObject], k := LINKS) -> void:
	for a in beacons:
		var others := beacons.filter(func(b: SpaceObject) -> bool: return b != a)
		others.sort_custom(func(x: SpaceObject, y: SpaceObject) -> bool:
				return a.global_position.distance_squared_to(x.global_position) \
						< a.global_position.distance_squared_to(y.global_position))
		for b: SpaceObject in others.slice(0, k):
			link(a, b)


## How far [param at] is from the middle of the nearest beam, metres; INF with none.
func distance_from(at: Vector3) -> float:
	return at.distance_to(nearest_point(at))


## The point nearest [param at] on the middle of a beam; Vector3.INF with none.
func nearest_point(at: Vector3) -> Vector3:
	var out := Vector3.INF
	for beam in _beams:
		if is_instance_valid(beam[0]) and is_instance_valid(beam[1]):
			var point := _nearest(beam, at)
			if at.distance_squared_to(point) < at.distance_squared_to(out):
				out = point
	return out


## The point nearest [param at] on the middle of the beam that leads to [param point] (a beacon,
## or a place on a beam's middle): the nearest, of a beacon's several. Vector3.INF with none.
func nearest_point_toward(point: Vector3, at: Vector3) -> Vector3:
	var out := Vector3.INF
	for beam in _beams:
		if is_instance_valid(beam[0]) and is_instance_valid(beam[1]) \
				and point.distance_squared_to(_nearest(beam, point)) < 1.0:
			var on_it := _nearest(beam, at)
			if at.distance_squared_to(on_it) < at.distance_squared_to(out):
				out = on_it
	return out


## The signal, 0 to 1, [param off] metres from a beam's middle for a sensor of
## [param sensitivity].
static func strength_at(off: float, sensitivity: float) -> float:
	if sensitivity <= 0.0:
		return 0.0
	var d := off / sqrt(sensitivity)
	return 1.0 / (1.0 + (d * d) / (HALF_M * HALF_M)) if d <= REACH_M else 0.0


## The strongest beam [param sensor] receives at [param from]: {strength: 0 to
## 1, toward: the world direction to its nearest point (zero right on it)}.
## Empty when it receives none.
func signal_at(from: Vector3, sensor: Sensor) -> Dictionary:
	var best := {}
	for beam in _beams:
		var strength := _strength(beam, from, sensor)
		if strength > best.get("strength", 0.0):
			best = {"strength": strength, "toward": (_nearest(beam, from) - from).normalized()}
	return best


## Whether a ship at [param from] detects [param object] by a beam that ends at
## it: [param sensor] receives the beam, or the ship is in the halo of the beacon
## at the other end (any sensor will do, as for the halo itself).
func reveals(sensor: Sensor, from: Vector3, object: SpaceObject) -> bool:
	for beam in _beams:
		if not is_instance_valid(beam[0]) or not is_instance_valid(beam[1]):
			continue
		if beam[0] != object and beam[1] != object:
			continue
		var other: SpaceObject = beam[1] if beam[0] == object else beam[0]
		if other.in_tachyon_halo(from) or _strength(beam, from, sensor) > 0.0:
			return true
	return false


## What [param sensor] receives of [param beam] at [param from]; a beam that
## lost a beacon is gone.
static func _strength(beam: Array, from: Vector3, sensor: Sensor) -> float:
	if sensor == null or not is_instance_valid(beam[0]) or not is_instance_valid(beam[1]):
		return 0.0
	return strength_at(from.distance_to(_nearest(beam, from)), sensor.tachyon_sensitive)


static func _nearest(beam: Array, from: Vector3) -> Vector3:
	return Geometry3D.get_closest_point_to_segment(from,
			(beam[0] as SpaceObject).global_position, (beam[1] as SpaceObject).global_position)
