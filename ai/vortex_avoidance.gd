class_name VortexAvoidance
extends RefCounted
## The way round an open jump vortex for NPC pilots not told to enter it (issue 9): its wall
## destroys a ship, its yellow mouth takes one to hyperspace, so to them the whole cone is solid,
## mouth included. Pure maths in the jump point's frame (VortexHazard: mouth at the origin, the
## cone along -Z). Entering is AiPilot.thread_vortex's; HullAvoidance asks this for each vortex.
##
## The cone is taken as round, as wide as its mouth's longer side. That makes it convex, so the
## room along a straight way has one minimum, and a ship flying square to the way out from its
## nearest point never gets nearer.

## Room left between a ship's hull and the cone (m): the pilot's safe window has the same.
const CLEARANCE := VortexApproach.MARGIN
## How much further out than that the corners of a way are (m).
const CORNER_MARGIN := 200.0
## A corner's distance from the axis, over the cone's there: from beside the cone the next corner,
## an eighth of a turn on, is in sight, and so is the one a quarter turn after that.
const CORNER_OUT := 2.0


## How far [param at] is from the cone, metres; 0 inside it.
static func room(hazard: VortexHazard, at: Vector3) -> float:
	return _from_cone(hazard, at).length()


## The way straight out of the cone (a direction) at [param at], inside it or not.
static func outward(hazard: VortexHazard, at: Vector3) -> Vector3:
	var off := _from_cone(hazard, at)
	if off.length() > 0.001:
		return off.normalized()
	if at.z > -1.0:
		return Vector3.BACK  # In the mouth itself.
	var rim := _rim(hazard)
	return (_side(at) * hazard.length + Vector3(0.0, 0.0, -rim)).normalized()


## The least room along the straight way from [param a] to [param b], metres.
static func room_along(hazard: VortexHazard, a: Vector3, b: Vector3) -> float:
	var low := 0.0
	var high := 1.0
	# Convex: a golden section search closes in on the one minimum.
	const G := 0.6180339887
	var x := 1.0 - G
	var y := G
	var at_x := room(hazard, a.lerp(b, x))
	var at_y := room(hazard, a.lerp(b, y))
	var least := minf(minf(room(hazard, a), room(hazard, b)), minf(at_x, at_y))
	for i in 20:
		if least <= 0.0:
			return 0.0
		if at_x < at_y:
			high = y
			y = x
			at_y = at_x
			x = high - G * (high - low)
			at_x = room(hazard, a.lerp(b, x))
			least = minf(least, at_x)
		else:
			low = x
			x = y
			at_x = at_y
			y = low + G * (high - low)
			at_y = room(hazard, a.lerp(b, y))
			least = minf(least, at_y)
	return least


## Where a ship of [param radius] at [param from] heads next to get to [param to] past the vortex:
## {"corner": the point, "stop": whether to wait there}. Empty when the straight way is clear.
## [param to] in the vortex, or too close to it: beside it, to wait for that to change.
static func way_round(hazard: VortexHazard, from: Vector3, to: Vector3, radius: float) -> Dictionary:
	var clear := radius + CLEARANCE
	if room(hazard, from) < clear:
		# Too close already (it opened round it, or it was pushed there): straight out.
		return {"corner": _beside(hazard, from, clear + CORNER_MARGIN), "stop": false}
	var stop := room(hazard, to) < clear
	if stop:
		if to.x * to.x + to.y * to.y < 1.0:  # On the axis: the side it comes from.
			to += _side(from)
		to = _beside(hazard, to, clear + CORNER_MARGIN)
	if room_along(hazard, from, to) >= clear:
		return {"corner": to, "stop": true} if stop else {}
	var corners := _corners(hazard, from, to, clear + CORNER_MARGIN)
	var ways := []  # [length, first corner, last corner]
	for c in corners.size():
		for d in corners.size():
			ways.append([from.distance_to(corners[c]) + corners[c].distance_to(corners[d])
					+ corners[d].distance_to(to), c, d])
	ways.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var from_here := {}  # Corner number -> whether the way to it is clear.
	var on_from := {}  # Corner number -> whether the way from it to the target is.
	for way: Array in ways:
		var c: int = way[1]
		var d: int = way[2]
		if not from_here.has(c):
			from_here[c] = room_along(hazard, from, corners[c]) >= clear
		if not from_here[c]:
			continue
		if not on_from.has(d):
			on_from[d] = room_along(hazard, corners[d], to) >= clear
		if on_from[d] and (c == d or room_along(hazard, corners[c], corners[d]) >= clear):
			return {"corner": corners[c], "stop": false}
	return {"corner": _beside(hazard, from, clear + CORNER_MARGIN), "stop": true}


## The velocity (relative to the vortex) that keeps a ship of [param radius] at [param local] out
## of it, or Vector3.INF when [param velocity] does already: when it could not stop at
## [param brake] m/s² before the cone, it loses its speed toward it and edges away.
static func keep_out(hazard: VortexHazard, local: Vector3, velocity: Vector3, radius: float,
		brake: float) -> Vector3:
	const LOOK := 2.0  # Seconds, besides the time to stop: room to turn first.
	const EDGE := 30.0  # m/s
	var clear := radius + CLEARANCE
	var ahead := velocity.length() * (LOOK + velocity.length() / (2.0 * maxf(brake, 0.1)))
	if room(hazard, local) - ahead >= clear:
		return Vector3.INF  # Nowhere near: most pilots, each tick.
	var out := outward(hazard, local)
	var toward := -velocity.dot(out)
	if toward <= 0.0:
		return Vector3.INF
	if room_along(hazard, local, local + velocity.normalized() * ahead) >= clear:
		return Vector3.INF
	return velocity + out * (toward + EDGE)


## Corners round the cone, [param clear] off it: eight about the axis, starting from
## [param from]'s side of it, level with each end of the way, between them, and past both ends.
static func _corners(hazard: VortexHazard, from: Vector3, to: Vector3, clear: float) -> Array[Vector3]:
	var front := clear
	var back := -hazard.length - clear
	var out: Array[Vector3] = []
	var side := _side(from)
	for z: float in [front, back, clampf(from.z, back, front), clampf(to.z, back, front),
			clampf((from.z + to.z) * 0.5, back, front)]:
		var rim := _rim(hazard)
		var wide := rim * clampf(1.0 + z / hazard.length, 0.0, 1.0) \
				+ clear * Vector2(rim, hazard.length).length() / hazard.length
		for i in 8:
			out.append(side.rotated(Vector3.BACK, i * TAU / 8.0) * wide * CORNER_OUT + Vector3(0.0, 0.0, z))
	return out


## The point [param clear] off the cone nearest [param at].
static func _beside(hazard: VortexHazard, at: Vector3, clear: float) -> Vector3:
	var off := _from_cone(hazard, at)
	if off.length() > 0.001:
		return at + off.normalized() * maxf(clear - off.length(), 0.0)
	# Inside: out through the wall beside it.
	return at + outward(hazard, at) * (_depth_in(hazard, at) + clear)


## How deep inside the cone's side [param at] is, metres.
static func _depth_in(hazard: VortexHazard, at: Vector3) -> float:
	var rim := _rim(hazard)
	var wide := rim * (1.0 + at.z / hazard.length)
	return maxf(wide - Vector2(at.x, at.y).length(), 0.0) * hazard.length / Vector2(rim, hazard.length).length()


## From the cone's nearest point to [param at]; zero inside it.
static func _from_cone(hazard: VortexHazard, at: Vector3) -> Vector3:
	var rim := _rim(hazard)
	var off := Vector2(at.x, at.y).length()
	var depth := -at.z
	if depth >= 0.0 and depth <= hazard.length and off <= rim * (1.0 - depth / hazard.length):
		return Vector3.ZERO
	var here := Vector2(off, depth)
	var wall := Geometry2D.get_closest_point_to_segment(here, Vector2(rim, 0.0), Vector2(0.0, hazard.length))
	var mouth := Vector2(minf(off, rim), 0.0)
	var near := mouth if here.distance_squared_to(mouth) < here.distance_squared_to(wall) else wall
	return _side(at) * (off - near.x) + Vector3(0.0, 0.0, near.y - depth)


static func _side(at: Vector3) -> Vector3:
	var across := Vector3(at.x, at.y, 0.0)
	return across.normalized() if across.length() > 0.001 else Vector3.RIGHT


static func _rim(hazard: VortexHazard) -> float:
	return maxf(hazard.mouth_width, hazard.mouth_height)
