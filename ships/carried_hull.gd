class_name CarriedHull
extends RefCounted
## Moves a flying ship's hull with it through each physics step.
##
## Some ships hold their collision shapes in bodies below their own (the
## Hyperion: 84 StaticBody3Ds from its model's import; its own body has none).
## In Jolt a static body has no velocity and stays put in the step, and Godot
## sends it its new place only at the next physics frame. Beside Babylon 5 the
## Hyperion moves 37.6 m a tick in Ran's frame: a fighter in its bay, moving
## with it, swept into hull that stood still and was stopped dead in the zone
## frame (frame run, 2026-12-09). The same bug as Babylon 5's on rails
## (OrbitRails, 2026-12-07), and the same cure: the hull bodies are made
## kinematic and each tick, before the step, are given the place the ship will
## have after it, so Jolt moves them over the step at the ship's velocity.
##
## A ship on rails is left to OrbitRails, which places its hull itself.

## Further than this from where they should be on the ship, the hull bodies are
## teleported, not moved (the ship was placed: a zone transfer, a ride), so
## they don't sweep through whatever lies between at an enormous speed.
const TELEPORT_DISTANCE := 50.0

var _ship: Ship
var _bodies: Array[PhysicsBody3D] = []
## Each body's place on the ship, taken once: the Hyperion's never move on it
## (turret bases are fixed; bay doors only switch their shapes off). A part that
## moves its hull bodies would need them read each tick, as OrbitRails does.
var _on_ship: Array[Transform3D] = []


func _init(ship: Ship) -> void:
	_ship = ship
	_bodies = OrbitRails.hull_of(ship)
	var from_ship := ship.global_transform.affine_inverse()
	for body in _bodies:
		_on_ship.append(from_ship * body.global_transform)
		# Static or not, Godot never sets a body's mode again.
		PhysicsServer3D.body_set_mode(body.get_rid(), PhysicsServer3D.BODY_MODE_KINEMATIC)


func is_empty() -> bool:
	return _bodies.is_empty()


## Before the step of a tick [param dt] long: the hull is given the ship's
## place after the step.
func carry(dt: float) -> void:
	var state := PhysicsServer3D.body_get_direct_state(_ship.get_rid())
	if state == null:
		return  # Not in a space.
	var now := state.transform  # Jolt's, as after_step uses: the node's may wait for the next frame.
	var after := now if _ship.freeze else after_step(state, dt)
	var teleport := false
	if not _bodies.is_empty():
		var jolt: Transform3D = PhysicsServer3D.body_get_state(_bodies[0].get_rid(),
				PhysicsServer3D.BODY_STATE_TRANSFORM)
		teleport = jolt.origin.distance_to(now * _on_ship[0].origin) > TELEPORT_DISTANCE
	for i in _bodies.size():
		var rid := _bodies[i].get_rid()
		if teleport:  # A kinematic body's new transform is a move over the step: teleport it static.
			PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_STATIC)
			PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, now * _on_ship[i])
			PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_KINEMATIC)
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, after * _on_ship[i])


## Where a free body in [param state] is after a step of [param dt], as Jolt
## moves it: its centre of mass on at its velocity, turned about that centre
## by its spin (Jolt's Body::AddRotationStep).
static func after_step(state: PhysicsDirectBodyState3D, dt: float) -> Transform3D:
	var t := state.transform
	var com_local := t.basis.inverse() * state.center_of_mass  # center_of_mass is a world offset.
	var com := t.origin + state.center_of_mass + state.linear_velocity * dt
	var basis := t.basis
	var turn := state.angular_velocity * dt
	if turn.length() > 1e-6:
		basis = Basis(turn.normalized(), turn.length()) * basis
	basis = basis.orthonormalized()
	return Transform3D(basis, com - basis * com_local)
