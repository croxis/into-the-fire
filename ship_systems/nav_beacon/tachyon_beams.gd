class_name TachyonBeams
extends RefCounted
## The tachyon beams joining a zone's nav beacons (owner's hyperspace design,
## 2026-12-05): each beacon to its LINKS nearest, so it may have more beams
## (others' nearest), or fewer (MIN_ANGLE, connect_nearest); later, content may add or cut beams. Server only: each
## System has one (System.beams), empty but in hyperspace; NavBeacons fills it.
##
## A beam's signal is 1 in its middle and falls off with the square of the
## distance from it (from the segment between its beacons: past an end, from
## that beacon): 0.9 at 300 m, 0.5 at HALF_M, nothing past REACH_M (owner,
## 2026-12-13). A sensor's tachyon channel (Sensor.tachyon_sensitive, S) widens
## that sqrt(S) times, whatever the zone does to the other channels
## (SensorMedium). Near its ends a beam is received from further off (owner,
## 2026-12-28), so a ship fresh out of a gate has time to lose its sideways
## speed: anywhere in the beacon's halo, narrowing to REACH_M at NARROW_FROM_M
## from the beacon. The signal is as weak there as its distance makes it: only
## the cut-off moves. While a ship has any signal it detects both the beam's
## beacons (Ship.sensor_check), so fog of war shows them on its side's HUD. In a
## beacon's halo it detects those joined to it too, on a beam or not (owner,
## 2026-12-28): a gate's exit points down one beam, off the others.

## How many of its nearest each beacon is joined to.
const LINKS := 3
## No two beams leave a beacon closer in angle than this, degrees: the longer goes.
const MIN_ANGLE := 20.0
## How far from its middle a beam's signal is half, metres.
const HALF_M := 900.0
## How far out it can be received at all, metres.
const REACH_M := 3000.0
## This far from its beacons a beam is no wider than that, metres. Raider
## carriers wait 50 km from a beacon, 3.3 km off the beam: it must not show there.
const NARROW_FROM_M := 50000.0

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


## Joins [param beacons]: each to its [param k] nearest, less the beams that
## run close to a shorter one. Taken shortest first, a beam is dropped when it
## leaves either beacon under MIN_ANGLE from a beam already kept there (owner,
## 2026-12-31), so a dropped beam never cuts another. The shortest beams that
## join every beacon are candidates too: the picks alone can leave a group cut
## off, and no shorter beam is ever near enough in angle to drop one of those.
func connect_nearest(beacons: Array[SpaceObject], k := LINKS) -> void:
	var pairs: Array[Array] = []
	for i in beacons.size():
		for j in range(i + 1, beacons.size()):
			pairs.append([beacons[i], beacons[j]])
	pairs.sort_custom(func(x: Array, y: Array) -> bool: return _length(x) < _length(y))
	var near := {}  # Beacon -> its k nearest.
	for a in beacons:
		var others := beacons.filter(func(b: SpaceObject) -> bool: return b != a)
		others.sort_custom(func(x: SpaceObject, y: SpaceObject) -> bool:
				return _length([a, x]) < _length([a, y]))
		near[a] = others.slice(0, k)
	var group := {}  # Beacon -> one it is already joined to, up to a root.
	for pair in pairs:
		var a: SpaceObject = pair[0]
		var b: SpaceObject = pair[1]
		var root_a := _root(group, a)
		var root_b := _root(group, b)
		var bridges := root_a != root_b
		if bridges:
			group[root_a] = root_b
		if (bridges or b in near[a] or a in near[b]) and not _crowded(a, b) and not _crowded(b, a):
			link(a, b)


static func _length(pair: Array) -> float:
	return (pair[0] as Node3D).global_position.distance_squared_to((pair[1] as Node3D).global_position)


static func _root(group: Dictionary, beacon: SpaceObject) -> SpaceObject:
	while group.has(beacon):
		beacon = group[beacon]
	return beacon


## Whether a beam already leaves [param from] under MIN_ANGLE from the way to [param to].
func _crowded(from: SpaceObject, to: SpaceObject) -> bool:
	var way := to.global_position - from.global_position
	for beam in _beams:
		var at := beam.find(from)
		if at >= 0 and way.angle_to((beam[1 - at] as Node3D).global_position - from.global_position) \
				< deg_to_rad(MIN_ANGLE):
			return true
	return false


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


## The beams [param at] is on, as an ordinary sensor receives them.
func beams_at(at: Vector3) -> Array[Array]:
	return _beams.filter(func(beam: Array) -> bool:
			return is_instance_valid(beam[0]) and is_instance_valid(beam[1]) \
					and at.distance_to(_nearest(beam, at)) <= reach_beside(beam, at))


## The signal, 0 to 1, [param off] metres from a beam's middle for a sensor of
## [param sensitivity], where the beam is received up to [param reach] out.
static func strength_at(off: float, sensitivity: float, reach := REACH_M) -> float:
	if sensitivity <= 0.0:
		return 0.0
	var d := off / sqrt(sensitivity)
	return 1.0 / (1.0 + (d * d) / (HALF_M * HALF_M)) if d <= reach else 0.0


## How far off a beam's middle, m, a sensor of [param sensitivity] reads a signal of
## [param strength] (strength_at), between its beacons.
static func off_at(strength: float, sensitivity: float) -> float:
	return minf(HALF_M * sqrt(1.0 / strength - 1.0), REACH_M) * sqrt(sensitivity)


## The beam [param sensor] receives at [param from]: {strength: 0 to 1, toward:
## the world direction to its nearest point (zero right on it)}. Empty when it
## receives none. The strongest, but where only the wide ends of beams are
## received, the one whose far beacon a ship facing [param facing] looks at most
## nearly (ZERO: the strongest there too): beside its gate's exit the strongest
## is the beam the exit points down, wherever the ship is bound.
func signal_at(from: Vector3, sensor: Sensor, facing := Vector3.ZERO) -> Dictionary:
	var best: Array = []
	var best_rank := 0.0
	for beam in _beams:
		var strength := _strength(beam, from, sensor)
		if strength <= 0.0:
			continue
		var rank := strength
		if strength_at(from.distance_to(_nearest(beam, from)), sensor.tachyon_sensitive) > 0.0:
			rank += 10.0  # Within its usual width: before any wide end.
		elif not facing.is_zero_approx():
			rank = 2.0 + facing.normalized().dot(from.direction_to(_far_end(beam, from)))
		if rank > best_rank:
			best_rank = rank
			best = [strength, beam]
	if best.is_empty():
		return {}
	return {"strength": best[0], "toward": (_nearest(best[1], from) - from).normalized()}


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


## The beams that start in a halo [param at] is in, as pairs of IDs: that halo's beacon, then the
## one at the beam's other end. A ship there detects both (reveals).
func relays_at(at: Vector3) -> PackedInt64Array:
	var out := PackedInt64Array()
	for beam in _beams:
		if not is_instance_valid(beam[0]) or not is_instance_valid(beam[1]):
			continue
		for i in 2:
			var here: SpaceObject = beam[i]
			if here.in_tachyon_halo(at):
				out.append_array([here.ship_id, (beam[1 - i] as SpaceObject).ship_id])
	return out


## What [param sensor] receives of [param beam] at [param from]; a beam that
## lost a beacon is gone.
static func _strength(beam: Array, from: Vector3, sensor: Sensor) -> float:
	if sensor == null or not is_instance_valid(beam[0]) or not is_instance_valid(beam[1]):
		return 0.0
	return strength_at(from.distance_to(_nearest(beam, from)), sensor.tachyon_sensitive, reach_beside(beam, from))


## How far out [param beam] is received beside [param from]: REACH_M, more near its beacons.
static func reach_beside(beam: Array, from: Vector3) -> float:
	var out := REACH_M
	for end: SpaceObject in beam:
		var halo := end.tachyon_halo_m
		if halo > REACH_M and halo < NARROW_FROM_M:
			out = maxf(out, remap(clampf(from.distance_to(end.global_position), halo, NARROW_FROM_M),
					halo, NARROW_FROM_M, halo, REACH_M))
	return out


static func _far_end(beam: Array, from: Vector3) -> Vector3:
	var a := (beam[0] as SpaceObject).global_position
	var b := (beam[1] as SpaceObject).global_position
	return b if from.distance_squared_to(a) < from.distance_squared_to(b) else a


static func _nearest(beam: Array, from: Vector3) -> Vector3:
	return Geometry3D.get_closest_point_to_segment(from,
			(beam[0] as SpaceObject).global_position, (beam[1] as SpaceObject).global_position)
