class_name VortexCharge
extends VortexEntry
## Into an open vortex at a run, for a raid that follows its prey out of a gate
## (AiPilot.charge_vortex; owner, 2026-12-31: only raids). Main engine on all the way from a
## hiding place some 11 km out, where VortexEntry slows to its ENTRY_SPEED: that one is still
## on its way when the gate closes.
##
## It can't brake again: from 650 m/s a Raider fighter needs some 11 km to stop, turned right about. So it is all in
## the aim. A Raider has no side jets either: what it drifts across its way, it turns its main
## engine against. Each time it steers it works out the quickest burn to its place in the mouth
## from how it moves now (burn), and points along that.
##
## It charges only while that works: the vortex fully open and open for long enough, and the way clear of
## the wall (is_clear). Otherwise it flies as VortexEntry does, which waits outside, brakes and
## lines up, goes round from behind, and goes in slowly. Ships in its way it doesn't see.

## Share of its main engine's push it plans with: the rest is for turning its nose.
const PLANNED_PUSH := 0.9
## The way in is clear of the wall by this much besides the ship's radius, m.
const ROOM := 2.0 * VortexApproach.MARGIN
## Points along the way in that is_clear looks at.
const LOOKS := 24
## A burn that takes longer than this is none (s).
const LONGEST := 90.0
## burn looks for the time it is there to within this, m.
const NEAR_ENOUGH := 0.5

var _charging := false  # Whether it charged when it last steered.


func _init(into: SpaceObject) -> void:
	super(into, null, 0, Vector2.INF)


func steer(ship: Ship) -> Array[Vector3]:
	var into := point()
	var hazard := into.get_component(VortexHazard) as VortexHazard if into else null
	var timeline := into.get_component(VortexTimeline) as VortexTimeline if into else null
	var tick := NetworkTime.tick
	if hazard == null or timeline == null or not timeline.is_open(tick):
		return super(ship)
	var frame := hazard.frame_at(tick).orthonormalized()
	var local := frame.affine_inverse() * ship.global_position
	var relative := frame.basis.inverse() * (ship.linear_velocity - OrbitRails.velocity_of(into, tick))
	var a := Steering.accelerations(ship)
	var nose := frame.basis.inverse() * -ship.global_basis.z
	var way := burn_once_turned(hazard, local, relative, ship.visual_radius(), a.forward * PLANNED_PUSH, nose,
			Steering.turn_about_seconds(ship))
	if way.is_empty() or not _makes_it(timeline, local, relative, way.seconds, a, tick):
		if _charging:
			_lane = Vector2.INF  # From here on VortexEntry's way in: its lane picked once, from here.
		_charging = false
		return super(ship)
	_charging = true
	var along: Vector3 = frame.basis * way.along
	return [Steering.aligned_throttle(ship, along * a.forward, along, a),
			Steering.turn_toward(ship, ship.global_basis.orthonormalized().transposed(), along * a.forward, along)]


## Whether it is through, [param seconds] from now, before its gate closes the vortex: ENTRY_MARGIN
## before, while it could still stop.
static func _makes_it(timeline: VortexTimeline, local: Vector3, relative: Vector3, seconds: float,
		a: Dictionary, tick: int) -> bool:
	var maker := timeline.maker()
	var control := maker.get_component(JumpGateControl) as JumpGateControl if maker else null
	if control == null:
		return true
	var stops := relative.z >= 0.0 or relative.z * relative.z < 2.0 * Steering.planned_brake(a) * local.z
	return seconds + (ENTRY_MARGIN if stops else 0.0) < control.closes_in(tick)


## burn for a ship whose nose points along [param nose] (the vortex's frame), and that takes [param turn_about]
## s to turn right about: from where it will be once turned. Empty too when, flown straight on until then and LOOKAHEAD
## longer, it would touch the wall or miss the safe window (VortexApproach.predict): too late to put right.
static func burn_once_turned(hazard: VortexHazard, local: Vector3, relative: Vector3, radius: float, push: float,
		nose: Vector3, turn_about: float) -> Dictionary:
	var now := burn(hazard, local, relative, radius, push)
	if now.is_empty():
		return now
	var turn := nose.angle_to(now.along) / PI * turn_about
	var look := VortexApproach.predict(hazard, local, relative, radius, turn + LOOKAHEAD)
	if look.wall < INF or (look.crosses < INF and not look.safe):
		return {}
	if look.crosses < turn:
		return now  # In, well inside, before it has turned.
	var way := burn(hazard, local + relative * turn, relative, radius, push)
	if not way.is_empty():
		way.seconds += turn
	return way


## The quickest way through the mouth of [param hazard]'s vortex for a ship of [param radius] at
## [param local] moving at [param relative] (its frame), its engine on all the way at
## [param push] m/s²: {"along": where to point it (unit), "seconds": until it is there}. Empty when there is
## none: behind the mouth, in it, or the way too near the wall.
static func burn(hazard: VortexHazard, local: Vector3, relative: Vector3, radius: float, push: float) -> Dictionary:
	if local.z <= 0.0 or push <= 0.0 or hazard.is_inside(local):
		return {}
	var from := local - place_in_mouth(hazard, local, relative, radius)
	# There after t when from + relative t + push t²/2 along = 0, for some direction along.
	# The first such t. What is left to cover then shrinks no faster than it closes (speed) and its burn grows
	# (push t), so each step goes as far as that allows: never past it, however short it holds.
	var seconds := 0.0
	var speed := relative.length()
	var left := from.length()
	while left > NEAR_ENOUGH:
		var rate := speed + push * seconds
		seconds += (sqrt(rate * rate + 2.0 * push * left) - rate) / push
		if seconds > LONGEST:
			return {}
		left = (from + relative * seconds).length() - 0.5 * push * seconds * seconds
	var along := -(from + relative * seconds).normalized()
	if not is_clear(hazard, local, relative, along * push, seconds, radius):
		return {}
	return {"along": along, "seconds": seconds}


## Where on the mouth it aims: where it crosses if it only keeps its speed, or is straight ahead of when it
## isn't closing, or the nearest to that well inside the safe window. The more from
## the side it comes, the nearer the middle: seen from there the mouth is narrow, and its near rim in the way.
static func place_in_mouth(hazard: VortexHazard, local: Vector3, relative: Vector3, radius: float) -> Vector3:
	var at := local
	if relative.z < -1.0:
		at += relative * (local.z / -relative.z)
	var window := VortexApproach.window(hazard, radius) * LANE_SHARE
	if window.x <= 0.0 or window.y <= 0.0:
		return Vector3.ZERO
	var well_inside := _within(at, window)
	# How square to the mouth it comes, seen from there, not from the middle: close in, a little off the
	# axis, that looked like coming from the side.
	return _within(well_inside, window * (local.z / local.distance_to(well_inside)))


## [param at] on the mouth's plane, brought in to the ellipse with half-widths [param half].
static func _within(at: Vector3, half: Vector2) -> Vector3:
	var out := Vector2(at.x / half.x, at.y / half.y).limit_length(1.0)
	return Vector3(out.x * half.x, out.y * half.y, 0.0)


## Whether a ship of [param radius] that burns at [param push] (m/s², a vector) for [param seconds] from
## [param local], moving at [param relative], stays in front of the mouth until then and ROOM off the wall.
static func is_clear(hazard: VortexHazard, local: Vector3, relative: Vector3, push: Vector3, seconds: float,
		radius: float) -> bool:
	for i in range(1, LOOKS + 1):
		var t := seconds * i / LOOKS
		var at := local + relative * t + push * (0.5 * t * t)
		if (i < LOOKS and at.z < 0.0) or hazard.wall_distance(at) < radius + ROOM:
			return false
	return true
