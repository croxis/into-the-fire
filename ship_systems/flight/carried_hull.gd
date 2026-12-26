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
var _last_drawn := Transform3D()  # carry_drawn: the ship's place at the last tick.
var _last_after: Variant = null  # carry_drawn: where the last tick sent it (Transform3D).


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
	if _ship.freeze:
		# Held (a ride, a dock): already placed for after the step, so one
		# tick of its motion from its hull (289 m beside Io) is no teleport.
		_move(now, now, _ship.motion_velocity().length() * dt * 1.5)
	else:
		_move(now, after_step(state, dt))


## A client, before the step of a tick [param dt] long, for a ship drawn here
## from snapshots (ShipSnapshots.draw: once a frame, kinematic): the hull is
## given the drawn place moved on by the drawn [param velocity], from the ship's
## latest draw or, with no draw since the last tick (a frame can run two), from
## where the last tick took it. So it moves with the ship as the pilot's
## predicted ship steps, instead of standing still between draws.
func carry_drawn(velocity: Vector3, dt: float) -> void:
	var drawn := _ship.global_transform
	var from := drawn
	# Exact: place() sets it exactly, and beside B5 (1.6e11 m out) is_equal_approx's
	# relative tolerance is 1,600 km.
	if drawn == _last_drawn and _last_after != null:
		from = _last_after
	_last_drawn = drawn
	_last_after = Transform3D(from.basis, from.origin + velocity * dt)
	_move(from, _last_after)


## The ship is no longer drawn here (its pilot predicts it): carry_drawn starts
## again from its next draw.
func forget_drawn() -> void:
	_last_after = null


## Moves the hull from the ship at [param now] to the ship at [param after]
## over the coming step. [param moved]: how far its motion alone may have put it
## from its hull.
func _move(now: Transform3D, after: Transform3D, moved := 0.0) -> void:
	var teleport := false
	if not _bodies.is_empty():
		var jolt: Transform3D = PhysicsServer3D.body_get_state(_bodies[0].get_rid(),
				PhysicsServer3D.BODY_STATE_TRANSFORM)
		teleport = jolt.origin.distance_to(now * _on_ship[0].origin) > TELEPORT_DISTANCE + moved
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
