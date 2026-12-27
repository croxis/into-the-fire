class_name EntryRide
extends RefCounted
## A ship's way into a yellow entry vortex (hyperspace slice 1c, owner
## 2026-12-05): from where it crossed the mouth to just past the transition
## depth, where VortexHazard sends it to hyperspace (JumpEntrance). Its pilot
## has lost control: the vortex sucks it in, speeding up evenly from the speed
## it crossed at. That speed is also what it leaves the blue exit at.
##
## Its lane: seen from outside, the ship keeps its place in the narrowing cone
## (its offset from the axis over the cone's size there stays the same), so it
## heads for the cone's point and ships entering together never meet. From
## inside, the vortex is a tunnel (VortexLook shrinks the pilot's own view with
## the cone) and the lane is parallel to it; the nose turns along the axis.
## An angled entry eases onto its lane over the first smooth ticks: its
## sideways speed fades out (a cubic, so its velocity has no jump), and the
## lane is wherever that drift leaves it, nudged in if it would end too close
## to the wall.
##
## A function of the tick and the ship's state at the mouth: the server and the
## pilot's client place the ship the same way (Ship.rides.follow), so the
## pilot's prediction has nothing to correct (ShipReconciler.ride_overrides).
## The server sends the pilot its ride (Ship._receive_entry_ride), which
## replaces the one their client started from its own prediction.

## How far past the transition depth it ends, metres: VortexHazard checks
## "at or past", from where the ship is.
const PAST_TRANSITION := 1.0
## Kept off the wall at the transition, besides the ship's radius, metres.
const WALL_MARGIN := 10.0
## Server: how long past its end a ship may wait for hyperspace to take it
## before it is lost (destroyed), ticks. Only if something went wrong.
const LOST_TICKS := 60

## The first tick it drives the ship (the tick it was found across the mouth).
var start_tick := 0
## The tick it reaches the end; it then holds the ship there until it leaves.
var end_tick := 0
## How many ticks its sideways drift takes to fade out.
var smooth_ticks := 0
## The vortex's frame: mouth centre, its cone along -Z.
var frame := Transform3D()
## Mouth to the cone's point, metres.
var length := 0.0
## How deep it ends, metres.
var end_depth := 0.0
## The ship at start_tick, and its velocity then.
var start := Transform3D()
var start_velocity := Vector3.ZERO
## Its lane: the point on the mouth's plane it heads in line with, once smooth.
var lane := Vector2.ZERO
## The vortex's own velocity (a gate's on rails beside Babylon 5, owner
## 2026-12-07): the path is worked out in the vortex's frame, from the ship's
## velocity relative to it, and carried along at it.
var drift := Vector3.ZERO
## The vortex's own acceleration then, m/s²: its rails curve. By Proxima's gate
## (0.9 m/s²) that is 1.8 m over a ride, more than PAST_TRANSITION: taken as
## straight, the ride never reached the transition (bug 2026-12-25).
var drift_acceleration := Vector3.ZERO


## The ride into [param hazard]'s vortex for a ship of [param radius] at
## [param ship] moving at [param velocity] (world space) at [param from_tick]:
## [param ticks] long, its sideways drift gone after [param smooth].
## [param vortex_velocity] and [param vortex_acceleration]: the vortex's own
## (OrbitRails.velocity_of, acceleration_of).
static func into(hazard: VortexHazard, ship: Transform3D, velocity: Vector3, radius: float,
		from_tick: int, ticks: int, smooth: int, vortex_velocity := Vector3.ZERO,
		vortex_acceleration := Vector3.ZERO) -> EntryRide:
	var ride := EntryRide.new()
	ride.drift = vortex_velocity
	ride.drift_acceleration = vortex_acceleration
	ride.frame = hazard.frame_at(from_tick).orthonormalized()
	ride.length = hazard.length
	ride.end_depth = hazard.transition_depth + PAST_TRANSITION
	ride.start = ship
	ride.start_velocity = velocity
	ride.start_tick = from_tick
	ride.end_tick = from_tick + maxi(1, ticks)
	ride.smooth_ticks = clampi(smooth, 0, ride.end_tick - from_tick)
	# Where its drift would take it: a cubic from its sideways rate to none
	# over the smoothing ends half that rate's distance on (no overshoot).
	var smooth_time := ride.smooth_ticks * NetworkTime.ticktime
	var natural := ride._lane_start() + ride._lane_rate() * smooth_time * 0.5
	# Nudged in if it would be closer than radius + margin to the wall at the end.
	var narrowing := 1.0 - ride.end_depth / ride.length
	var mouth := hazard.mouth_radius_toward(Vector3(natural.x, natural.y, 0.0))
	var farthest := maxf(0.0, mouth - (radius + WALL_MARGIN) / maxf(narrowing, 0.001))
	ride.lane = natural.limit_length(farthest)
	return ride


## Whether it drives the ship at [param tick]: from its start, for good (it
## never gives the ship back: hyperspace takes it, or the vortex's collapse).
func drives(tick: int) -> bool:
	return tick >= start_tick


## The speed it crossed the mouth at, relative to the vortex, metres per
## second: its speed out of the blue exit (JumpEntrance).
func entry_speed() -> float:
	return _relative_velocity().length()


## Where the ship is at the start of [param tick] (held at the end after it).
func transform_at(tick: int) -> Transform3D:
	var t := clampf((tick - start_tick) * NetworkTime.ticktime, 0.0, _duration())
	var d := _depth_at(t)
	var u := _lane_at(t)
	var across := u * (1.0 - d / length)
	return Transform3D(_basis_at(t), frame * Vector3(across.x, across.y, -d)
			+ _carried(tick))


## Its velocity at the start of [param tick], along its path (for snapshots);
## none once held at its end.
func velocity_at(tick: int) -> Vector3:
	if tick > end_tick or tick < start_tick:
		return _drift_at(tick)  # Held, moving with the vortex.
	var t := (tick - start_tick) * NetworkTime.ticktime
	var d := _depth_at(t)
	var rate := _depth_rate_at(t)
	var u := _lane_at(t)
	# across = u (1 - d / L): across' = u' (1 - d / L) - u d' / L.
	var across := _lane_rate_at(t) * (1.0 - d / length) - u * rate / length
	return frame.basis * Vector3(across.x, across.y, -rate) + _drift_at(tick)


## How far the vortex has carried the path by [param tick].
func _carried(tick: int) -> Vector3:
	var t := (tick - start_tick) * NetworkTime.ticktime
	return drift * t + drift_acceleration * (0.5 * t * t)


## The vortex's velocity at [param tick].
func _drift_at(tick: int) -> Vector3:
	return drift + drift_acceleration * (tick - start_tick) * NetworkTime.ticktime


## For the network: plain values.
func to_data() -> Dictionary:
	return {"start_tick": start_tick, "end_tick": end_tick, "smooth_ticks": smooth_ticks, "frame": frame,
		"length": length, "end_depth": end_depth, "start": start, "start_velocity": start_velocity,
		"lane": lane, "drift": drift, "drift_acceleration": drift_acceleration}


## From to_data(), or null for an empty dictionary (no ride).
static func from_data(data: Dictionary) -> EntryRide:
	if data.is_empty():
		return null
	var ride := EntryRide.new()
	ride.start_tick = data.get("start_tick", 0)
	ride.end_tick = data.get("end_tick", 0)
	ride.smooth_ticks = data.get("smooth_ticks", 0)
	ride.frame = data.get("frame", Transform3D())
	ride.length = data.get("length", 1.0)
	ride.end_depth = data.get("end_depth", 0.0)
	ride.start = data.get("start", Transform3D())
	ride.start_velocity = data.get("start_velocity", Vector3.ZERO)
	ride.lane = data.get("lane", Vector2.ZERO)
	ride.drift = data.get("drift", Vector3.ZERO)
	ride.drift_acceleration = data.get("drift_acceleration", Vector3.ZERO)
	return ride


## Its velocity at the mouth relative to the vortex.
func _relative_velocity() -> Vector3:
	return start_velocity - drift


func _duration() -> float:
	return (end_tick - start_tick) * NetworkTime.ticktime


func _start_local() -> Vector3:
	return frame.affine_inverse() * start.origin


func _start_depth() -> float:
	return -_start_local().z


## Its inward speed at the start: never outward, and no faster than would
## take it to the end at an even speed (or it would have to slow down).
func _start_rate() -> float:
	var inward := -(frame.basis.inverse() * _relative_velocity()).z
	return clampf(inward, 0.0, maxf(0.0, end_depth - _start_depth()) / _duration())


## How deep it is [param t] seconds in: speeding up evenly from its start rate.
func _depth_at(t: float) -> float:
	var d0 := _start_depth()
	var v0 := _start_rate()
	var total := _duration()
	var s := t / total
	return d0 + v0 * t + (end_depth - d0 - v0 * total) * s * s


func _depth_rate_at(t: float) -> float:
	var total := _duration()
	return _start_rate() + 2.0 * (end_depth - _start_depth() - _start_rate() * total) * t / (total * total)


## The mouth-plane point the ship is in line with at the start.
func _lane_start() -> Vector2:
	var local := _start_local()
	return Vector2(local.x, local.y) / (1.0 - _start_depth() / length)


## How fast that point moves at the start, from its sideways velocity.
func _lane_rate() -> Vector2:
	var v := frame.basis.inverse() * _relative_velocity()
	# across = u (1 - d / L): across' = u' (1 - d / L) - u d' / L.
	return (Vector2(v.x, v.y) + _lane_start() * _start_rate() / length) / (1.0 - _start_depth() / length)


## Its lane [param t] seconds in: a cubic from its start and rate to its lane,
## at rest, over the smoothing.
func _lane_at(t: float) -> Vector2:
	var smooth := smooth_ticks * NetworkTime.ticktime
	if t >= smooth or smooth <= 0.0:
		return lane
	var s := t / smooth
	var h00 := 2.0 * s * s * s - 3.0 * s * s + 1.0
	var h10 := s * s * s - 2.0 * s * s + s
	var h01 := -2.0 * s * s * s + 3.0 * s * s
	return _lane_start() * h00 + _lane_rate() * smooth * h10 + lane * h01


func _lane_rate_at(t: float) -> Vector2:
	var smooth := smooth_ticks * NetworkTime.ticktime
	if t >= smooth or smooth <= 0.0:
		return Vector2.ZERO
	var s := t / smooth
	var d00 := 6.0 * s * s - 6.0 * s
	var d10 := 3.0 * s * s - 4.0 * s + 1.0
	var d01 := -6.0 * s * s + 6.0 * s
	return (_lane_start() * d00 + lane * d01) / smooth + _lane_rate() * d10


## Its basis [param t] seconds in: turning from how it came in to its nose
## along the axis (inward), by the shortest turn, so its roll stays.
func _basis_at(t: float) -> Basis:
	var smooth := smooth_ticks * NetworkTime.ticktime
	var s := 1.0 if smooth <= 0.0 else clampf(t / smooth, 0.0, 1.0)
	var from := start.basis.orthonormalized().get_rotation_quaternion()
	var to := _facing().get_rotation_quaternion()
	return Basis(from.slerp(to, smoothstep(0.0, 1.0, s)))


## Its basis with the nose (its -Z) along the axis, inward: the start basis,
## turned the shortest way.
func _facing() -> Basis:
	var b := start.basis.orthonormalized()
	var nose := -b.z
	var inward := -frame.basis.z.normalized()
	if nose.dot(inward) < -0.9999:
		return Basis(b.y, PI) * b  # Facing straight out: a half turn about its up.
	return Basis(Quaternion(nose, inward)) * b
