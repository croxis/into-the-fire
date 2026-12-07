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
## One static body holds the hull of the ship last asked about: the shapes of
## the ship's own body and of the bodies under it (turret bases, Babylon 5's
## rotating section, inner bodies), where they are on the ship now. The shapes
## are the ship's own (shared, not copied). A space answers queries as soon as
## a body's shapes change, without being stepped.

var _space: RID
var _body: RID
var _state: PhysicsDirectSpaceState3D
var _loaded_id := 0
var _loaded_tick := -1
## Ship instance id -> its hull_bodies, found once: walking Babylon 5's 541
## nodes took 66 us of a 74 us load (2026-12-07). A body added under a ship
## later isn't seen; one freed makes its ship's list be found again.
var _bodies: Dictionary[int, Array] = {}


func _init() -> void:
	_space = PhysicsServer3D.space_create()
	PhysicsServer3D.space_set_active(_space, false)  # Never stepped: queries only.
	_body = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(_body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_space(_body, _space)
	_state = PhysicsServer3D.space_get_direct_state(_space)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		PhysicsServer3D.free_rid(_body)
		PhysicsServer3D.free_rid(_space)


## How far along [param a] to [param b] (0 to 1), points in [param ship]'s own
## frame (its body's transform, inverted, times the world point), a bolt of
## [param radius] first touches its hull now; INF when it doesn't. The hull is
## reloaded when the ship asked about or [param tick] changes (a server tick,
## or any count that changes when hulls may have moved): shots near two ships
## at once reload it each time (fine for a few; a probe body per ship would
## need a space each, should fights get big).
func fraction(ship: Ship, a: Vector3, b: Vector3, radius: float, tick: int) -> float:
	if a == b:
		return INF
	if ship.get_instance_id() != _loaded_id or tick != _loaded_tick:
		_load(ship)
		_loaded_id = ship.get_instance_id()
		_loaded_tick = tick
	var hit := ShotField._sweep(_state, a, b, radius, [])
	return hit.fraction if not hit.is_empty() else INF


func _load(ship: Ship) -> void:
	PhysicsServer3D.body_clear_shapes(_body)
	var to_ship := ship.global_transform.affine_inverse()
	for body: PhysicsBody3D in _hull_bodies_of(ship):
		var on_ship := Transform3D.IDENTITY if body == ship else to_ship * body.global_transform
		for owner in body.get_shape_owners():
			if body.is_shape_owner_disabled(owner):
				continue
			var at := on_ship * body.shape_owner_get_transform(owner)
			for i in body.shape_owner_get_shape_count(owner):
				PhysicsServer3D.body_add_shape(_body, body.shape_owner_get_shape(owner, i).get_rid(), at)


func _hull_bodies_of(ship: Ship) -> Array:
	var id := ship.get_instance_id()
	var bodies: Array = _bodies.get(id, [])
	if bodies.is_empty() or not bodies.all(func(b: Object) -> bool: return is_instance_valid(b)):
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
