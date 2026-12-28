class_name Steering
extends RefCounted
## The maths an NPC pilot's manoeuvres share (AiPilot, server only): what its ship
## can do, how fast it may go and still stop, and the throttles that change its
## velocity or turn its nose. No state: what is measured is kept on the ship.

## Cruise speed, in m/s.
const CRUISE_SPEED := 250.0
## Share of the reverse thrust it plans its braking with.
const BRAKE_MARGIN := 0.8
## A ship without reverse thrust brakes with its main engines after a turn:
## it plans with this share of their acceleration.
const FLIP_BRAKE_SHARE := 0.5
## Turning about to brake: how much longer it allows than the quickest turn.
const FLIP_TURN_ROOM := 1.4
## Close in, it slows to this share of the remaining distance per second, so it
## settles on a point instead of circling it (the braking curve alone is too
## fast for a pilot that must turn first).
const APPROACH_RATE := 0.25
## Seconds to close a velocity difference at full thrust: smaller is snappier.
const RESPONSE := 0.25
## The same, gently: settling on a point, in formation, or going into a bay.
const HOLD_RESPONSE := 1.0
## Rotation: throttle per radian of heading error, and per rad/s of spin.
const TURN_GAIN := 2.0
const SPIN_DAMPING := 1.0
## A ship slow to turn is damped more than SPIN_DAMPING, to this damping ratio
## (turn_gains): its nose settles on the aim instead of swinging across it.
const TURN_DAMPING_RATIO := 0.8
## A standing aim error is corrected at most this fast (an integral, per second).
const AIM_INTEGRAL_GAIN := 2.0
## With its nose within this of straight up or down (the sine of the angle), which way to roll
## level says little and swings about: it doesn't roll.
const LEVEL_LEAST := 0.3
## Below this velocity change (m/s) it points at the target instead.
const SETTLE_SPEED := 5.0
## The last stretch to an approach point, or to a place to wait beside it (m): flown
## no faster than its weakest jets can stop it from. Further out it brakes as anywhere.
const DOCK_CAREFUL := 1000.0
## A ship without side jets (a Raider fighter), close to where it stops, turns its main
## engines on any drift over this (m/s), as nothing else stops it.
const JETLESS_DRIFT := 1.0
## Within this distance of a point to hold it settles gently: nose on the
## target, small thrust (HOLD_RESPONSE seconds to close a velocity difference)
## instead of turning to chase each small change, which overshoots round a
## moving anchor.
const SETTLE_DISTANCE := 300.0
## How far off its way a ship slow to turn leans its nose to correct its drift (rad).
const SLOW_LEAN := 0.25


## The ship's accelerations at full throttle, m/s²: "forward" (main engines),
## "reverse", "lateral" and "vertical" (the weaker of each pair). Measured the
## way its engines really push (Engines.request_thrust, then their net force):
## many thrusters are angled, so their rated forces don't simply add up.
## Measured once per ship; the helm sets the real throttles later the same
## tick, so measuring leaves nothing behind.
static func accelerations(ship: Ship) -> Dictionary:
	if ship.has_meta(&"ai_accelerations"):
		return ship.get_meta(&"ai_accelerations")
	var out := {"forward": 0.0, "reverse": 0.0, "lateral": 0.0, "vertical": 0.0}
	var engines := ship.get_node_or_null("Engines")
	if engines == null or ship.mass <= 0.0:
		return out
	out.forward = _push(engines, Vector3(0, 0, -1), ship.mass)
	out.reverse = _push(engines, Vector3(0, 0, 1), ship.mass)
	out.lateral = minf(_push(engines, Vector3(1, 0, 0), ship.mass), _push(engines, Vector3(-1, 0, 0), ship.mass))
	out.vertical = minf(_push(engines, Vector3(0, 1, 0), ship.mass), _push(engines, Vector3(0, -1, 0), ship.mass))
	engines.request_thrust(Vector3.ZERO, Vector3.ZERO)
	ship.set_meta(&"ai_accelerations", out)
	return out


## Acceleration along [param direction] (ship frame) at full throttle that way.
static func _push(engines: Node, direction: Vector3, mass: float) -> float:
	engines.request_thrust(direction, Vector3.ZERO)
	return maxf(engines.linear_force.dot(direction), 0.0) / mass


## How hard [param ship]'s pilot damps its spin and corrects a standing aim
## error, per axis (pitch, yaw, roll): {"damping", "integral"}. A turn is a
## spring (TURN_GAIN x angle) and a damper, pushed at the ship's own turning
## acceleration a: its damping ratio is damping / 2 x sqrt(a / TURN_GAIN). With
## the Starfury's gains a Raider fighter (0.26 rad/s²) had 0.18: it swung 10 to
## 30 degrees across its target for good, and the integral fed the swing (it
## does once above a x damping x TURN_GAIN; a quarter of that is safe).
## Measured once per ship, as accelerations, but not while it is held still (a
## VortexRide): a frozen body's inertia reads as 1, which looked like a ship that
## turns in an instant.
static func turn_gains(ship: Ship) -> Dictionary:
	if ship.has_meta(&"ai_turn_gains"):
		return ship.get_meta(&"ai_turn_gains")
	var damping := Vector3.ONE * SPIN_DAMPING
	var integral := Vector3.ONE * AIM_INTEGRAL_GAIN
	var engines := ship.get_node_or_null("Engines")
	var body := PhysicsServer3D.body_get_direct_state(ship.get_rid())
	if engines and body and not ship.freeze:
		# In the ship's frame, as FlightIntegrator takes it.
		var r := body.transform.basis.orthonormalized()
		var inverse_inertia := r.transposed() * body.inverse_inertia_tensor * r
		var measured := false
		for i in 3:
			var a := INF  # The weaker way round, of those it can turn.
			for way: float in [1.0, -1.0]:
				var axis := Vector3.ZERO
				axis[i] = way
				engines.request_thrust(Vector3.ZERO, axis)
				var turn: float = engines.torque_force[i] * way * inverse_inertia[i][i]
				if turn > 0.0:
					a = minf(a, turn)
			if a < INF:
				measured = true
				damping[i] = maxf(SPIN_DAMPING, 2.0 * TURN_DAMPING_RATIO * sqrt(TURN_GAIN / a))
				integral[i] = minf(AIM_INTEGRAL_GAIN, 0.25 * a * damping[i] * TURN_GAIN)
		engines.request_thrust(Vector3.ZERO, Vector3.ZERO)
		if measured:  # Else its jets aren't ready, or are all out: ask again.
			ship.set_meta(&"ai_turn_gains", {"damping": damping, "integral": integral})
	return {"damping": damping, "integral": integral}


## Whether a ship with accelerations [param a] can stop whichever way it points: it has side
## jets and reverse thrust, so it needn't turn to stay in place.
static func stops_any_way(a: Dictionary) -> bool:
	return minf(a.lateral, a.vertical) > 0.0 and a.reverse >= a.forward * HelmCapability.FLIP_SHARE


## The deceleration a ship with accelerations [param a] plans to stop at (m/s²).
static func planned_brake(a: Dictionary) -> float:
	return BRAKE_MARGIN * (a.reverse if a.reverse >= a.forward * HelmCapability.FLIP_SHARE \
			else a.forward * FLIP_BRAKE_SHARE)


## Speed toward a point [param distance] away (negative: away from it) that it
## can still stop from at [param brake], easing in near it; at most cruise.
static func closing_speed(distance: float, brake: float) -> float:
	var d := absf(distance)
	return signf(distance) * minf(CRUISE_SPEED, minf(sqrt(2.0 * brake * d), d * APPROACH_RATE))


## The speed to stop from in [param distance], braking at [param brake] down to the last
## DOCK_CAREFUL metres and at [param last] over those.
static func careful_speed(distance: float, brake: float, last: float) -> float:
	var careful := minf(distance, DOCK_CAREFUL)
	return sqrt(2.0 * last * careful + 2.0 * brake * (distance - careful))


## The speed to fly at [param distance] from a point close to a station, to stop there:
## over the last DOCK_CAREFUL metres, what its weakest jets can brake from; before that,
## braking at [param brake] down to it. On its brakes alone a cargo shuttle came in too
## fast to bend its way, and slid past into the station's ring. Waiting and docking share
## this, or a ship cleared on its way in would find itself far too fast. Jets it doesn't
## have don't count: a Raider fighter has none to its sides, and would creep in.
static func near_station_speed(distance: float, brake: float, a: Dictionary) -> float:
	var weakest := brake
	for jets: float in [a.lateral, a.vertical]:
		if jets > 0.0:
			weakest = minf(weakest, jets * BRAKE_MARGIN)
	return careful_speed(distance, brake, weakest)


## About how long [param ship]'s pilot takes to turn right about and stop turning (s): from
## its jets' turning acceleration, back out of the damping it was given (turn_gains), with
## room for a turn that isn't flat out.
static func turn_about_seconds(ship: Ship) -> float:
	var damping: Vector3 = turn_gains(ship).damping
	var rate := 2.0 * TURN_DAMPING_RATIO / maxf(damping.x, damping.y)
	return FLIP_TURN_ROOM * 2.0 * sqrt(PI / TURN_GAIN) / rate


## The direction from [param way] (a unit vector) toward [param aim], no more than SLOW_LEAN off it.
static func lean(way: Vector3, aim: Vector3) -> Vector3:
	var off := way.angle_to(aim)
	var axis := way.cross(aim)
	if off <= SLOW_LEAN or axis.length_squared() < 0.000001:
		return aim.normalized() if off <= SLOW_LEAN else way
	return way.rotated(axis.normalized(), SLOW_LEAN)


## [throttle, rotation throttle] (AiPilot.steer) that changes [param ship]'s velocity by
## [param change] (system space), nose toward it, or, once that is small, toward
## [param to_target].
static func toward(ship: Ship, change: Vector3, to_target: Vector3) -> Array[Vector3]:
	var to_local := ship.global_basis.orthonormalized().transposed()
	return [throttle_toward(to_local * change, accelerations(ship)), turn_toward(ship, to_local, change, to_target)]


## Per-axis throttle toward the velocity change [param change_local].
static func throttle_toward(change_local: Vector3, a: Dictionary, response := RESPONSE) -> Vector3:
	var t := Vector3.ZERO
	t.x = clampf(change_local.x / (a.lateral * response), -1.0, 1.0) if a.lateral > 0.0 else 0.0
	t.y = clampf(change_local.y / (a.vertical * response), -1.0, 1.0) if a.vertical > 0.0 else 0.0
	# -Z is forward: the main engines push toward -Z, the reverse ones toward +Z.
	var along: float = a.forward if change_local.z < 0.0 else a.reverse
	t.z = clampf(change_local.z / (along * response), -1.0, 1.0) if along > 0.0 else 0.0
	return t


## throttle_toward for [param change] (system space), its engines along its nose only once it
## is within FLIP_ALIGNED of [param along], the way they should push: burning while it still turned, a
## heavy ship pushed itself off its way faster than its side jets could undo.
static func aligned_throttle(ship: Ship, change: Vector3, along: Vector3, a: Dictionary) -> Vector3:
	var throttle := throttle_toward(ship.global_basis.orthonormalized().transposed() * change, a, RESPONSE)
	var off := along.angle_to(-ship.global_basis.z)
	if along != Vector3.ZERO and minf(off, PI - off) > HelmCapability.FLIP_ALIGNED:
		throttle.z = 0.0
	return throttle


## Rotation throttle turning the nose (-Z) toward the velocity change wanted,
## or toward the target once that change is small; roll is only damped, unless
## [param up] (system space) is given: then it rolls its top toward that, as hard as
## that is long (at most 1).
## [param aim_spin]: how fast the aim itself turns (system space, rad/s), as a
## crossing target's line of sight does. Spin is damped toward it, not to zero,
## so the nose keeps up instead of trailing by spin x damping / gain (2.5
## degrees, 40 m at 1 km, for a Starfury crossing at 100 m/s).
static func turn_toward(ship: Ship, to_local: Basis, change: Vector3, to_target: Vector3,
		aim_spin := Vector3.ZERO, up := Vector3.ZERO) -> Vector3:
	var aim := change if change.length() > SETTLE_SPEED else to_target
	var spin := ship.local_angular_velocity
	var want_spin := to_local * aim_spin
	want_spin.z = 0.0  # No roll wanted.
	var rotation := (want_spin - spin) * (turn_gains(ship).damping as Vector3)
	if aim.length() > 0.01:
		var nose := Vector3(0, 0, -1)
		var want := (to_local * aim).normalized()
		var axis := nose.cross(want)
		var angle := nose.angle_to(want)
		if axis.length() < 0.0001 and angle > 1.0:
			axis = Vector3.UP  # Straight behind: turn either way.
		if axis.length() > 0.0001:
			var turn := axis.normalized() * angle * TURN_GAIN
			rotation.x += turn.x
			rotation.y += turn.y
	var top := to_local * up.normalized()
	if Vector2(top.x, top.y).length() > LEVEL_LEAST:
		rotation.z += atan2(-top.x, top.y) * TURN_GAIN * up.length()  # About +Z, its top (+Y) goes toward -X.
	return rotation.clamp(-Vector3.ONE, Vector3.ONE)
