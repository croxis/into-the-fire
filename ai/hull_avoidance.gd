class_name HullAvoidance
extends RefCounted
## Server: the way round stations and capital ships for NPC pilots flying to a
## waypoint (AiPilot.steer). They flew straight at it, and one that started
## beside Babylon 5 flew into its hull (found 2026-12-13). One per System, made
## when first used (System.hull_avoidance).
##
## When the straight way meets a big hull, the pilot heads for a corner of a
## box round it, the one that makes the shortest clear way; or the first of two
## corners when one isn't enough. Asked again as it goes, so it turns for its
## waypoint as soon as the way there is clear. Hulls are tested as shots are, in
## their own frame (HullProbe), with a few rays side by side, so a way has room
## for the ship: a sphere that wide, swept past Babylon 5, took 38 ms a search.
##
## Open jump vortices are flown round the same way (VortexAvoidance, issue 9).
##
## A rotating section is solid all the way round (_sweeps): the gaps between a
## trade station's spokes are clear when a pilot looks, and closed as it gets there.

## Room a way leaves between its line and the hull (m).
const CLEARANCE := 50.0
## How far outside the hull's box its corners are (m): room to turn round them.
const CORNER_MARGIN := 200.0

var _system: System
var _probe := HullProbe.new()
var _boxes := {}  # Ship instance id -> AABB of its hull, in its own frame.
var _swept := {}  # Ship instance id -> its _sweeps.
var _vortices: Array[VortexHazard] = []  # Those here in physics frame _vortices_at.
var _vortices_at := -1
var _asked := 0  # Its hull is read again for each question: hulls turn.


func _init(system: System) -> void:
	_system = system


## The way round the first big hull or vortex between [param ship] and
## [param target] (system space): {"hull": that ship (or jump point), "corner":
## where to head, in its own frame, since Babylon 5 moves kilometres a second,
## "stop": true to wait there (the target is in a vortex)}. Empty when the straight
## way is clear, or no way round is found. [param line_only]: the way counts as
## clear when its line is, with no room beside it.
func way_round(ship: Ship, target: Vector3, line_only := false) -> Dictionary:
	var from := ship.global_position
	var best := {}
	var nearest := INF
	_asked += 1
	for hull in _system.get_ships():
		if hull == ship or not (hull.is_station or hull.is_capital) or hull.is_queued_for_deletion():
			continue
		var at := hull.global_position
		if Geometry3D.get_closest_point_to_segment(at, from, target).distance_to(at) > hull.visual_radius() + CLEARANCE:
			continue
		var to_hull := hull.global_transform.affine_inverse()
		var a := to_hull * from
		var b := to_hull * target
		var touch := _first_touch(hull, a, b, line_only)
		if touch >= nearest:
			continue  # Clear (INF), or another hull comes first: this one after that.
		var corner := _round(hull, box_of(hull), a, b)
		if corner != b:  # None when it is going to this hull itself (Raiders at Babylon 5).
			nearest = touch
			best = {"hull": hull, "corner": corner}
	return _past_vortex(ship, from, target if best.is_empty() else from.lerp(target, nearest), best)


## [param otherwise], or the way round a vortex between [param from] and [param to].
func _past_vortex(ship: Ship, from: Vector3, to: Vector3, otherwise: Dictionary) -> Dictionary:
	for hazard in vortices():
		var to_vortex := hazard.object.global_transform.affine_inverse()
		var way := VortexAvoidance.way_round(hazard, to_vortex * from, to_vortex * to, ship.visual_radius())
		if not way.is_empty():
			way["hull"] = hazard.object
			return way
	return otherwise


## The jump vortices here that aren't closed yet, from when they start to open:
## one opening is open before a ship on its way there is past. Looked up once a
## physics frame, for every pilot.
func vortices() -> Array[VortexHazard]:
	var frame := Engine.get_physics_frames()
	if frame != _vortices_at:
		_vortices_at = frame
		_vortices.clear()
		for object in _system.get_objects():
			var hazard := object.get_component(VortexHazard) as VortexHazard if not object is Ship else null
			if hazard:
				_vortices.append(hazard)
	return _vortices.filter(func(h: Variant) -> bool: return is_instance_valid(h) and h.object.is_inside_tree() \
			and not h.object.is_queued_for_deletion())


## The box round [param hull]'s hull bodies, in its own frame.
func box_of(hull: Ship) -> AABB:
	var id := hull.get_instance_id()
	if not _boxes.has(id):
		if _boxes.size() > 64:  # Forget ships long gone.
			_boxes.clear()
		var box := AABB()
		var started := false
		var to_hull := hull.global_transform.affine_inverse()
		for body in HullProbe.hull_bodies(hull):
			var on_hull := Transform3D.IDENTITY if body == hull else to_hull * body.global_transform
			var part := on_hull * _extent(body)
			if part.has_surface() or part.has_volume():
				box = box.merge(part) if started else part
				started = true
		_boxes[id] = box
	return _boxes[id]


## The space [param hull]'s rotating sections turn through, a cylinder each:
## {"to": from the hull's frame to the cylinder's (its axis Z, its middle the
## origin), "radius", "height"}, with CLEARANCE round it. Found once: a section
## turns about its own axis, so its cylinder stays where it is.
func _sweeps(hull: Ship) -> Array:
	var id := hull.get_instance_id()
	if not _swept.has(id):
		if _swept.size() > 64:  # Forget ships long gone.
			_swept.clear()
		var out := []
		var to_hull := hull.global_transform.affine_inverse()
		for section: RotatingSection in hull.find_children("*", "RotatingSection", true, false):
			var to_section := section.global_transform.affine_inverse()
			var box := AABB()
			var started := false
			for body: PhysicsBody3D in section.find_children("*", "PhysicsBody3D", true, false):
				var part := (to_section * body.global_transform) * _extent(body)
				box = box.merge(part) if started else part
				started = true
			if not started:
				continue
			# To its sides, not its box's corners: those reach past a ring by 40%.
			var far := box.position.abs().max(box.end.abs())
			var middle := Transform3D(Basis(), Vector3(0.0, 0.0, box.get_center().z))
			out.append({"to": (to_hull * section.global_transform * middle).affine_inverse(),
					"radius": maxf(far.x, far.y) + CLEARANCE, "height": box.size.z + 2.0 * CLEARANCE})
		_swept[id] = out
	return _swept[id]


## How far along [param a] to [param b] (0 to 1, both in [param hull]'s frame)
## the way enters what a rotating section turns through; INF when it doesn't.
## Not counted when either end is in there: a ship between the spokes, or a
## place close to Babylon 5's drum. Only the hull itself can say then.
func _enters_sweep(hull: Ship, a: Vector3, b: Vector3) -> float:
	var first := INF
	for sweep: Dictionary in _sweeps(hull):
		var from: Vector3 = sweep.to * a
		var to: Vector3 = sweep.to * b
		if _is_in(sweep, from) or _is_in(sweep, to):
			continue
		var touch := Geometry3D.segment_intersects_cylinder(from, to, sweep.height, sweep.radius)
		if not touch.is_empty():
			first = minf(first, from.distance_to(touch[0]) / maxf(from.distance_to(to), 1e-9))
	return first


static func _is_in(sweep: Dictionary, at: Vector3) -> bool:
	return absf(at.z) <= sweep.height * 0.5 and Vector2(at.x, at.y).length() <= sweep.radius


## The box round [param body], in its own frame: that of the model it is the
## hull of (a body made from a mesh sits under it), at once; else its shapes'
## (by their debug meshes: 0.1 s for all of Babylon 5's 1.5 million points).
func _extent(body: PhysicsBody3D) -> AABB:
	var model := body.get_parent() as MeshInstance3D
	if model and model.mesh:
		return body.transform.affine_inverse() * model.mesh.get_aabb()
	var box := AABB()
	var started := false
	for owner in body.get_shape_owners():
		if body.is_shape_owner_disabled(owner):
			continue
		for i in body.shape_owner_get_shape_count(owner):
			var part := body.shape_owner_get_transform(owner) \
					* body.shape_owner_get_shape(owner, i).get_debug_mesh().get_aabb()
			box = box.merge(part) if started else part
			started = true
	return box


## The corner to head for from [param a] to get to [param b], both in
## [param hull]'s frame; [param b] when no way round is found. Ways by one
## corner, or two on one face of the box (nothing is in between those), are
## tried shortest first.
func _round(hull: Ship, box: AABB, a: Vector3, b: Vector3) -> Vector3:
	var wide := box.grow(CORNER_MARGIN)
	var ways := []  # [length, first corner, last corner], by corner number.
	for c in 8:
		var to_first := a.distance_to(wide.get_endpoint(c))
		if to_first <= CORNER_MARGIN:
			continue  # It is at this one: it would stay there instead of going on.
		for d in 8:
			if (c ^ d) == 7:
				continue  # Opposite corners: straight through the box.
			ways.append([to_first + wide.get_endpoint(c).distance_to(wide.get_endpoint(d))
					+ wide.get_endpoint(d).distance_to(b), c, d])
	ways.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	var from_a := {}  # Corner number -> whether the way to it is clear.
	var to_b := {}
	for way: Array in ways:
		var c: int = way[1]
		var d: int = way[2]
		if not from_a.has(c):
			from_a[c] = _clear(hull, a, wide.get_endpoint(c))
		if not from_a[c]:
			continue
		if not to_b.has(d):
			to_b[d] = _clear(hull, wide.get_endpoint(d), b)
		if to_b[d]:
			return wide.get_endpoint(c)
	return b


## Whether a ship can fly straight from [param a] to [param b] past
## [param hull] (its frame), with room beside it.
func _clear(hull: Ship, a: Vector3, b: Vector3) -> bool:
	return _first_touch(hull, a, b, false) == INF


## How far along [param a] to [param b] (0 to 1) [param hull] is first in the
## way, INF when it isn't: of the line, and unless [param line_only] of four
## beside it, CLEARANCE off, and of what its rotating sections turn through. One that starts or ends inside the hull, where
## there is no such room at [param a] or [param b] itself, isn't counted.
func _first_touch(hull: Ship, a: Vector3, b: Vector3, line_only: bool) -> float:
	var first := _probe.fraction(hull, a, b, 0.0, _asked)
	if line_only:
		return first
	first = minf(first, _enters_sweep(hull, a, b))
	if first != INF:
		return first
	var along := (b - a).normalized()
	var side := along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized() * CLEARANCE
	var up := side.cross(along)
	for off: Vector3 in [side, -side, up, -up]:
		if _probe.fraction(hull, a, a + off, 0.0, _asked) == INF \
				and _probe.fraction(hull, b, b + off, 0.0, _asked) == INF:
			first = minf(first, _probe.fraction(hull, a + off, b + off, 0.0, _asked))
	return first
