class_name HullProbe
extends RefCounted
## Server: tests a shot against one ship's hull in that ship's own frame, in a
## small physics space of its own near the origin.
##
## Jolt's broadphase tests rays and shape casts in single precision, even in our
## double-precision build. A star system's zone has the star at its origin, so
## Babylon 5 is 1.58e11 m out, where floats are 16 km apart: a ray that wasn't
## axis-aligned could miss a hull it passed straight through (found 2026-12-06;
## owner chose this fix, option 2). Here the hull sits at the origin and the
## shot's stretch is moved into the ship's frame, so Jolt only sees numbers a
## few kilometres at most.
##
## Each ship asked about has a static probe body holding its hull: the shapes
## of the ship's own body and of the bodies under it (turret bases, Babylon 5's
## rotating section, inner bodies), where they are on the ship now. The shapes
## are the ship's own (shared, not copied). Only the body of the ship asked
## about is in the space. Building a body is what costs (the Raider carrier's 84
## shapes took 0.95 ms, moving them 9 us, swapping bodies 12 us; 2026-12-14):
## with one body for every ship, shots and sight lines near Babylon 5 and a
## carrier at once rebuilt it on almost every question, and the server fell to
## 1 to 9 fps. So a body is built once, and on a new tick its shapes are moved
## to where they are now; built again only when the ship's shapes change. A
## space answers queries as soon as a body's shapes change, without being
## stepped.

var _space: RID
var _state: PhysicsDirectSpaceState3D
var _loaded_id := 0
var _loaded_tick := -1
## Ship instance id -> its probe body, the shapes in it (their RIDs, in order),
## and the tick they were placed for.
var _probes: Dictionary[int, RID] = {}
var _probe_shapes: Dictionary[int, Array] = {}
var _probe_ticks: Dictionary[int, int] = {}
var _in_space := RID()  # The probe body in the space now.
## How many times a probe body was built from its ship's shapes (tests).
var builds := 0
## From this many probe bodies, those of ships that are gone are freed.
const FORGET_FROM := 64
## Ship instance id -> its hull_bodies, found once: walking Babylon 5's 541
## nodes took 66 us of a 74 us load (2026-12-07). A body added under a ship
## later isn't seen; one freed makes its ship's list be found again.
var _bodies: Dictionary[int, Array] = {}
## The queries and results [method _sweep] reuses (Godot 4.8's _into queries fill result objects instead of
## allocating a dictionary or array per call), and a sphere shape per bolt radius, each a server-side shape.
var _ray := PhysicsRayQueryParameters3D.new()
var _ray_result := PhysicsIntersectRayResult3D.new()
var _sphere_query := PhysicsShapeQueryParameters3D.new()
var _cast_result := PhysicsCastMotionResult3D.new()
var _rest_result := PhysicsGetRestInfoResult3D.new()
var _spheres: Dictionary[float, SphereShape3D] = {}


func _init() -> void:
	_space = PhysicsServer3D.space_create()
	PhysicsServer3D.space_set_active(_space, false)  # Never stepped: queries only.
	_state = PhysicsServer3D.space_get_direct_state(_space)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for body: RID in _probes.values():
			PhysicsServer3D.free_rid(body)
		PhysicsServer3D.free_rid(_space)


## How far along [param a] to [param b] (0 to 1), points in [param ship]'s own
## frame (its body's transform, inverted, times the world point), a bolt of
## [param radius] first touches its hull now; INF when it doesn't. Its parts
## are placed again when [param tick] changes (a server tick, or any count that
## changes when hulls may have moved).
func fraction(ship: Ship, a: Vector3, b: Vector3, radius: float, tick: int) -> float:
	if a == b:
		return INF
	if ship.get_instance_id() != _loaded_id or tick != _loaded_tick:
		_load(ship, tick)
		_loaded_id = ship.get_instance_id()
		_loaded_tick = tick
	return _sweep(a, b, radius)


## How far along [param a] to [param b] (0 to 1) a bolt of [param radius] first touches the loaded hull,
## INF when it doesn't. Radius 0 is a ray; otherwise a sphere swept along the way (cast_motion finds how
## far it gets, get_rest_info whether it touched something there).
func _sweep(a: Vector3, b: Vector3, radius: float) -> float:
	if radius <= 0.0:
		_ray.from = a
		_ray.to = b
		if not _state.intersect_ray_into(_ray, _ray_result):
			return INF
		return a.distance_to(_ray_result.position) / maxf(a.distance_to(b), 1e-9)
	var sphere := _spheres.get(radius) as SphereShape3D
	if sphere == null:
		if _spheres.size() > 64:  # Radii grow with a bolt's age: forget old ones.
			_spheres.clear()
		sphere = SphereShape3D.new()
		sphere.radius = radius
		_spheres[radius] = sphere
	_sphere_query.shape = sphere
	_sphere_query.transform = Transform3D(Basis(), a)
	_sphere_query.motion = b - a
	if not _state.cast_motion_into(_sphere_query, _cast_result):
		return INF  # Nothing in the way.
	var reach := _cast_result.unsafe_fraction
	_sphere_query.transform.origin = a + (b - a) * reach
	_sphere_query.motion = Vector3.ZERO
	return reach if _state.get_rest_info_into(_sphere_query, _rest_result) else INF


## Puts [param ship]'s probe body in the space, its parts where they are at
## [param tick].
func _load(ship: Ship, tick: int) -> void:
	var id := ship.get_instance_id()
	var body: RID = _probes.get(id, RID())
	if not body.is_valid():
		_forget_gone()
		body = PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
		_probes[id] = body
	if _probe_ticks.get(id, -1) != tick or not _probe_shapes.has(id):
		_place(ship, body)
		_probe_ticks[id] = tick
	if body != _in_space:
		if _in_space.is_valid():
			PhysicsServer3D.body_set_space(_in_space, RID())
		PhysicsServer3D.body_set_space(body, _space)
		_in_space = body


## Puts [param ship]'s shapes in its probe [param body] where they are on the
## ship now: moved when they are the same shapes as last time, else built anew.
func _place(ship: Ship, body: RID) -> void:
	var shapes := []
	var places: Array[Transform3D] = []
	var to_ship := ship.global_transform.affine_inverse()
	for part: PhysicsBody3D in _hull_bodies_of(ship):
		var on_ship := Transform3D.IDENTITY if part == ship else to_ship * part.global_transform
		for owner in part.get_shape_owners():
			if part.is_shape_owner_disabled(owner):
				continue
			var at := on_ship * part.shape_owner_get_transform(owner)
			for i in part.shape_owner_get_shape_count(owner):
				shapes.append(part.shape_owner_get_shape(owner, i).get_rid())
				places.append(at)
	var id := ship.get_instance_id()
	if _probe_shapes.has(id) and shapes == _probe_shapes[id]:
		for i in places.size():
			PhysicsServer3D.body_set_shape_transform(body, i, places[i])
		return
	PhysicsServer3D.body_clear_shapes(body)
	for i in shapes.size():
		PhysicsServer3D.body_add_shape(body, shapes[i], places[i])
	_probe_shapes[id] = shapes
	builds += 1


## How many probe bodies it holds (tests).
func held() -> int:
	return _probes.size()


## Frees the probe bodies of ships that are gone, once there are many.
func _forget_gone() -> void:
	if _probes.size() < FORGET_FROM:
		return
	for id: int in _probes.keys():
		if not is_instance_id_valid(id):
			if _probes[id] == _in_space:
				_in_space = RID()
			PhysicsServer3D.free_rid(_probes[id])
			_probes.erase(id)
			_probe_shapes.erase(id)
			_probe_ticks.erase(id)
			_bodies.erase(id)


func _hull_bodies_of(ship: Ship) -> Array:
	var id := ship.get_instance_id()
	var bodies: Array = _bodies.get(id, [])
	if bodies.is_empty() or not bodies.all(func(b: Variant) -> bool: return is_instance_valid(b)):  # Variant: a freed one is no Object.
		if _bodies.size() > 512:  # Forget ships long gone.
			_bodies.clear()
		bodies = hull_bodies(ship)
		_bodies[id] = bodies
	return bodies


## The physics bodies a shot can hit on [param ship]: its own and those under
## it that belong to it, not its crew (inside the hull) or another ship.
static func hull_bodies(ship: Ship) -> Array[PhysicsBody3D]:
	var out: Array[PhysicsBody3D] = [ship]
	for node in ship.find_children("*", "PhysicsBody3D", true, false):
		if node is CharacterBody3D or node is Ship:
			continue
		if ShotField._ship_of(node) == ship:
			out.append(node as PhysicsBody3D)
	return out
