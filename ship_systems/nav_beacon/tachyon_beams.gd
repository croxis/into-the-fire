class_name TachyonBeams
extends RefCounted
## The tachyon beams joining a zone's nav beacons (owner's hyperspace design,
## 2026-12-05): each beacon to its LINKS nearest, so it may have more beams
## (others' nearest); later, content may add or cut beams. Server only: each
## System has one (System.beams), empty but in hyperspace; NavBeacons fills it.
##
## A beam's signal falls off with the square of the distance from it (from the
## segment between its beacons: past an end, from that beacon), [member strength]
## at 1 km. A sensor's tachyon channel (Sensor.tachyon_sensitive, S) picks it up
## where signal x S > 1, whatever the zone does to the other channels
## (SensorMedium). A ship that picks up a beam detects both its beacons
## (Ship.sensor_check), so fog of war shows them on its side's HUD.

## How many of its nearest each beacon is joined to.
const LINKS := 3
## A beam's signal at 1 km from it. 0.36: a sensitivity of 1 holds it within
## 600 m (the design's example tolerance for a Starfury; tune with currents).
const STRENGTH := 0.36

var strength := STRENGTH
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


## Whether [param sensor] at [param from] picks up a beam that ends at
## [param object], so detects it.
func reveals(sensor: Sensor, from: Vector3, object: SpaceObject) -> bool:
	if _beams.is_empty() or sensor.tachyon_sensitive <= 0.0:
		return false
	for beam in _beams:
		if beam[0] != object and beam[1] != object:
			continue
		if not is_instance_valid(beam[0]) or not is_instance_valid(beam[1]):
			continue
		var off := from.distance_to(Geometry3D.get_closest_point_to_segment(from,
				(beam[0] as SpaceObject).global_position, (beam[1] as SpaceObject).global_position))
		var km_squared := maxf(off * off / 1e6, 1e-9)
		if strength / km_squared * sensor.tachyon_sensitive > 1.0:
			return true
	return false
