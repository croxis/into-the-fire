class_name JumpRunPilot
extends RefCounted
## --jump (test player, with --launch): flies its ship into the nearest jump
## gate's vortex by itself, for automated lag runs of a jump (entry ride,
## hyperspace, the ride out of the blue exit). Translation only, no turns: per
## axis of the ship it thrusts toward the velocity that takes it to the next
## waypoint, relative to the gate (on rails beside Babylon 5 the gate moves at
## 2.26 km/s). Waypoints, in the vortex's frame (mouth at the origin, the cone
## along -Z): from far out on the axis, first 3 km to one side (Babylon 5 sits
## on the axis in Ran) and in along that lane; near the mouth, onto the axis
## 2 km out, then in along it; from beside or behind it, first out wide (it may
## pass near the wall: a test aid, not a pilot).
## Across hyperspace it flies straight at the next beacon at the speed limit:
## the entry its gate opens there faces it, so that is the way in too.

## Its top speed relative to the gate, and the speed it goes in at, m/s.
const MAX_SPEED := 300.0
const ENTRY_SPEED := 300.0
## Its speed across hyperspace, m/s: the zone's limit (System.speed_limit).
const CROSSING_SPEED := 2000.0
## The deceleration it plans to stop with, m/s^2 (a Starfury slides at about 8).
const BRAKING := 5.0
## Speed errors smaller than this get no thrust on that axis, m/s.
const DEADBAND := 3.0
## On the axis means within this of it, metres.
const ON_AXIS := 300.0
## The lane in from far out: this far beside the axis, until this close in front.
const LANE_SIDE := 3000.0
const LANE_END := 12000.0


## The waypoint, in the vortex's frame, for a ship at [param local] (same frame).
static func waypoint(local: Vector3) -> Vector3:
	var across := Vector2(local.x, local.y)
	var side := across.normalized() if across.length() > 1.0 else Vector2.RIGHT
	if local.z > LANE_END and across.length() < LANE_SIDE - 500.0:
		# Far out on the axis: Babylon 5 is there (29.5 km out in Ran), so first
		# out to one side, then along a lane beside the axis.
		return Vector3(side.x * LANE_SIDE, side.y * LANE_SIDE, local.z)
	if local.z > LANE_END:
		return Vector3(side.x * LANE_SIDE, side.y * LANE_SIDE, LANE_END - 1000.0)
	if local.z > -100.0 and across.length() < ON_AXIS:
		return Vector3(0.0, 0.0, -3000.0)  # In along the axis, right through the mouth.
	if local.z > 1000.0:
		return Vector3(0.0, 0.0, 2000.0)  # Onto the axis, in front.
	return Vector3(side.x * 5000.0, side.y * 5000.0, 5000.0)  # Out wide and round to the front.


## The velocity it wants relative to the vortex, world space, for a ship at
## world [param at] and a vortex at [param mouth].
static func wanted_velocity(at: Vector3, mouth: Transform3D) -> Vector3:
	var to_mouth := mouth.affine_inverse()
	var local := to_mouth * at
	var target := waypoint(local)
	var way := mouth * target - at
	if target.z < 0.0:
		return mouth.basis.orthonormalized() * Vector3(0.0, 0.0, -ENTRY_SPEED)
	var speed := minf(MAX_SPEED, sqrt(2.0 * BRAKING * way.length()))
	return way.normalized() * speed if way.length() > 1.0 else Vector3.ZERO


## Full-thrust inputs, -1, 0 or 1 per axis of the ship (its X right, Y up, -Z
## nose), for a ship at [param ship] moving at [param velocity] relative to a
## vortex at [param mouth].
static func thrust(ship: Transform3D, velocity: Vector3, mouth: Transform3D) -> Vector3i:
	return thrust_toward(ship, velocity, wanted_velocity(ship.origin, mouth))


## The velocity it wants in hyperspace at [param at], bound for a beacon at
## [param beacon].
static func crossing_velocity(at: Vector3, beacon: Vector3) -> Vector3:
	return (beacon - at).normalized() * CROSSING_SPEED


## As [method thrust], toward [param wanted] velocity (both in the same frame).
static func thrust_toward(ship: Transform3D, velocity: Vector3, wanted: Vector3) -> Vector3i:
	var error := ship.basis.orthonormalized().inverse() * (wanted - velocity)
	var out := Vector3i.ZERO
	for axis in 3:
		if absf(error[axis]) > DEADBAND:
			out[axis] = 1 if error[axis] > 0.0 else -1
	return out


## The input actions [param thrust] presses: [pressed, released].
static func actions_for(thrust: Vector3i) -> Array[PackedStringArray]:
	var pressed := PackedStringArray()
	var released := PackedStringArray()
	var pairs := [["slide_left_full", "slide_right_full"], ["slide_down_full", "slide_up_full"],
			["forward_full_thrust", "backward_full_thrust"]]
	for axis in 3:
		var minus: String = pairs[axis][0]
		var plus: String = pairs[axis][1]
		if thrust[axis] < 0:
			pressed.append(minus)
			released.append(plus)
		elif thrust[axis] > 0:
			pressed.append(plus)
			released.append(minus)
		else:
			released.append(minus)
			released.append(plus)
	return [pressed, released]
