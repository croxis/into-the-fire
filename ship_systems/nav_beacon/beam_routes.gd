class_name BeamRoutes
extends RefCounted
## The shortest way over tachyon beams from one nav beacon to another (#109). Works on plain
## data, so the server's TachyonBeams and a client's chart (NavCharts) can both use it:
## [param places] is beacon ID -> its place, [param beams] pairs of IDs one after another, as
## BeamSense.relays has them.


## The beacons from [param from] to [param to], both included, in the order to fly them.
## Empty: no way there, or either is not in [param places].
static func find(places: Dictionary, beams: PackedInt64Array, from: int, to: int) -> PackedInt64Array:
	if not places.has(from) or not places.has(to):
		return PackedInt64Array()
	var joined := {}  # ID -> the IDs it has beams to.
	for i in range(0, beams.size() - 1, 2):
		if places.has(beams[i]) and places.has(beams[i + 1]):
			joined.get_or_add(beams[i], []).append(beams[i + 1])
			joined.get_or_add(beams[i + 1], []).append(beams[i])
	var far := {from: 0.0}
	var before := {}
	var open := {from: true}
	while not open.is_empty():  # Dijkstra; a few dozen beacons at most.
		var here: int = open.keys().reduce(func(a: int, b: int) -> int: return a if far[a] <= far[b] else b)
		if here == to:
			break
		open.erase(here)
		for next: int in joined.get(here, []):
			var way: float = far[here] + (places[here] as Vector3).distance_to(places[next])
			if way < far.get(next, INF):
				far[next] = way
				before[next] = here
				open[next] = true
	if not far.has(to):
		return PackedInt64Array()
	var out := PackedInt64Array([to])
	while out[0] != from:
		out.insert(0, before[out[0]])
	return out


## How long [param route] (find) is, metres.
static func length_of(places: Dictionary, route: PackedInt64Array) -> float:
	var out := 0.0
	for i in range(1, route.size()):
		out += (places[route[i - 1]] as Vector3).distance_to(places[route[i]])
	return out


## The beacons at the ends of the beam that passes nearest [param at]. Empty without beams.
static func nearest_beam(places: Dictionary, beams: PackedInt64Array, at: Vector3) -> PackedInt64Array:
	var out := PackedInt64Array()
	var least := INF
	for i in range(0, beams.size() - 1, 2):
		if not places.has(beams[i]) or not places.has(beams[i + 1]):
			continue
		var off := at.distance_squared_to(
				Geometry3D.get_closest_point_to_segment(at, places[beams[i]], places[beams[i + 1]]))
		if off < least:
			least = off
			out = PackedInt64Array([beams[i], beams[i + 1]])
	return out
