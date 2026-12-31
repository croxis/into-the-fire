class_name StarMapLayout
extends RefCounted
## Where the star map draws each star (#109; owner, 2026-12-31: three views to choose from).
## All take the stars' places in light years, Sol at the origin, seen from the celestial north
## (x right, y up), and give flat positions, y down, in units of their own: the map fits them.
##
## The same stars always give the same picture. FLAT and COMPRESSED go by each star's own place, so
## another star hardly moves the rest; TRANSIT is worked out from the beams, and may.

enum View { TRANSIT, FLAT, COMPRESSED }

const TITLES := {View.TRANSIT: "Transit map", View.FLAT: "True distances", View.COMPRESSED: "Star map"}
## COMPRESSED: distances from Sol grow as the logarithm past about this many light years.
const NEAR_LY := 3.0
## COMPRESSED: stars are pushed apart to this share of the map's radius.
const GAP := 0.17
## TRANSIT: at most this often every star is tried in the places beside it.
const PASSES := 12


## [param stars]: ID -> place, light years; [param beams]: pairs of IDs. ID -> Vector2.
static func place(view: View, stars: Dictionary, beams: PackedInt64Array) -> Dictionary:
	match view:
		View.TRANSIT:
			return transit(stars, beams)
		View.FLAT:
			return flat(stars)
	return compressed(stars)


static func flat(stars: Dictionary) -> Dictionary:
	var out := {}
	for id in stars:
		out[id] = Vector2(stars[id].x, -stars[id].y)
	return out


static func compressed(stars: Dictionary) -> Dictionary:
	var out := _log(stars)
	var radius := 0.0
	for id in out:
		radius = maxf(radius, out[id].length())
	var gap := radius * GAP
	var ids := _sorted(stars)
	for step in 100:
		var moved := false
		for i in ids.size():
			for j in range(i + 1, ids.size()):
				var way: Vector2 = out[ids[j]] - out[ids[i]]
				var short := gap - way.length()
				if short < gap * 0.01:
					continue
				var push := (way.normalized() if way.length() > 0.0001 else Vector2.RIGHT.rotated(float(j))) * short * 0.5
				out[ids[i]] -= push
				out[ids[j]] += push
				moved = true
		if not moved:
			break
	return out


## The right way from Sol, by the logarithm of the distance.
static func _log(stars: Dictionary) -> Dictionary:
	var out := {}
	for id in stars:
		var place_ly: Vector3 = stars[id]
		out[id] = Vector2(place_ly.x, -place_ly.y).normalized() * log(1.0 + place_ly.length() / NEAR_LY)
	return out


## On a grid, beams level, upright or at 45 degrees (bend). Starts from the compressed map, then moves
## each star to a place beside it, or swaps two, while that makes the picture simpler.
static func transit(stars: Dictionary, beams: PackedInt64Array) -> Dictionary:
	var ids := _sorted(stars)
	var from := _log(stars)
	var size := Vector2i.ONE * maxi(3, ceili(sqrt(ids.size() * 4.0)))
	var box := Rect2()
	for i in ids.size():
		box = Rect2(from[ids[i]], Vector2.ZERO) if i == 0 else box.expand(from[ids[i]])
	var at := {}  # ID -> cell.
	var in_cell := {}  # Cell -> ID.
	for id in ids:
		var wanted: Vector2 = (from[id] - box.position) / box.size.max(Vector2.ONE * 0.001) * Vector2(size - Vector2i.ONE)
		var cell := _free_cell(wanted, size, in_cell)
		at[id] = cell
		in_cell[cell] = id
	var edges: Array[PackedInt64Array] = []
	for i in range(0, beams.size() - 1, 2):
		if at.has(beams[i]) and at.has(beams[i + 1]):
			edges.append(PackedInt64Array([beams[i], beams[i + 1]]))
	for step in PASSES:
		var better := false
		for id in ids:
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					var was: Vector2i = at[id]
					var cell := was + Vector2i(dx, dy)
					if cell == was or not Rect2i(Vector2i.ZERO, size).has_point(cell):
						continue
					var other: int = in_cell.get(cell, 0)
					var before := _tangle(at, edges, id, other)
					at[id] = cell
					if other:
						at[other] = was
					if _tangle(at, edges, id, other) < before - 0.001:
						in_cell[cell] = id
						in_cell.erase(was)
						if other:
							in_cell[was] = other
						better = true
					else:
						at[id] = was
						if other:
							at[other] = cell
		if not better:
			break
	var out := {}
	for id in ids:
		out[id] = Vector2(at[id])
	return out


static func _free_cell(wanted: Vector2, size: Vector2i, in_cell: Dictionary) -> Vector2i:
	var best := Vector2i.ZERO
	var least := INF
	for x in size.x:
		for y in size.y:
			var off := wanted.distance_squared_to(Vector2(x, y))
			if off < least and not in_cell.has(Vector2i(x, y)):
				least = off
				best = Vector2i(x, y)
	return best


## How untidy the beams of [param a] and [param b] are, and what those two stand on: long beams, crossings,
## and most of all beams that run through a star.
static func _tangle(at: Dictionary, edges: Array[PackedInt64Array], a: int, b: int) -> float:
	var out := 0.0
	for i in edges.size():
		var edge := edges[i]
		var moves := a in edge or b in edge
		var line := bend(Vector2(at[edge[0]]), Vector2(at[edge[1]]))
		for id in at:
			if (moves or id == a or id == b) and not id in edge and _touches(line, Vector2(at[id])):
				out += 25.0
		if not moves:
			continue
		out += line[0].distance_to(line[1]) + line[1].distance_to(line[2])
		for j in edges.size():
			var other := edges[j]
			if j == i or ((a in other or b in other) and j < i) or edge[0] in other or edge[1] in other:
				continue
			if _cross(line, bend(Vector2(at[other[0]]), Vector2(at[other[1]]))):
				out += 8.0
	return out


## A beam on the transit map: at 45 degrees first, then level or upright: [from, corner, to].
static func bend(from: Vector2, to: Vector2) -> PackedVector2Array:
	var way := to - from
	var slant := minf(absf(way.x), absf(way.y))
	return PackedVector2Array([from, from + Vector2(signf(way.x), signf(way.y)) * slant, to])


static func _touches(line: PackedVector2Array, point: Vector2) -> bool:
	for i in 2:
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, line[i], line[i + 1])) < 0.3:
			return true
	return false


static func _cross(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	for i in 2:
		for j in 2:
			if Geometry2D.segment_intersects_segment(a[i], a[i + 1], b[j], b[j + 1]) != null:
				return true
	return false


## Nearest Sol first: an order that doesn't hang on IDs.
static func _sorted(stars: Dictionary) -> Array:
	var ids := stars.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
			var by: float = stars[a].length_squared() - stars[b].length_squared()
			return a < b if is_zero_approx(by) else by < 0.0)
	return ids
