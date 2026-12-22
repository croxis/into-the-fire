class_name VortexRide
extends RefCounted
## A ship's way out of a blue exit vortex (hyperspace slice 1b, owner
## 2026-12-05): from the transition depth to the mouth, facing out, with no
## control. It keeps its place in the widening cone (slice 1c, owner: its
## offset from the axis over the cone's size stays the same, a straight line
## from the cone's point), so ships arriving together keep apart; from inside,
## where the vortex is a tunnel (VortexLook), that is parallel to it, as on
## the way in (EntryRide). It slows to [member exit_speed] at the mouth, where its pilot has
## it back from [member end_tick], already flying out.
##
## A function of the tick alone: the server and the pilot's client place the
## ship the same way, so the pilot's own prediction has nothing to correct
## (ShipReconciler.ride_overrides). Spawn data (Ship.ride_data) brings it to
## the pilot's client with the ship.

## The first tick it drives the ship.
var start_tick := 0
## The tick the pilot has the ship back (it no longer drives it).
var end_tick := 0
## Where the ship is at start_tick, facing out.
var start := Transform3D()
## Where it is at end_tick: the mouth, same basis.
var end := Transform3D()
## Its speed out of the mouth, metres per second, relative to the vortex.
var exit_speed := 0.0
## The vortex's own velocity (a gate's on rails beside Babylon 5, owner
## 2026-12-07; zero in hyperspace): the path is carried along at it.
var drift := Vector3.ZERO


## The ride out of an exit vortex with frame [param frame] (mouth centre, its
## cone along -Z, ships leaving along +Z, [param length] metres to its point)
## for a ship [param offset] off the axis (in the frame's X and Y),
## [param depth] metres in, leaving at [param speed] after [param ticks] ticks
## from [param from_tick]. A length of 0 (or no deeper than depth): parallel.
## [param drift]: the vortex's velocity (OrbitRails.velocity_of), at which the
## whole path moves; [param frame] is where the vortex is at from_tick.
static func out_of(frame: Transform3D, offset: Vector2, depth: float, speed: float,
		from_tick: int, ticks: int, length := 0.0, drift := Vector3.ZERO, roll := 0.0) -> VortexRide:
	var ride := VortexRide.new()
	ride.drift = drift
	var f := frame.orthonormalized()
	# A ship's nose is its -Z: turned half round from the frame, it faces out
	# (+Z). Its up is [param roll] radians from the frame's Y toward its X, as it
	# went in (roll_in): the mouth is an ellipse, and the pilot keeps their roll
	# against it (owner, 2026-12-12).
	var up := f.basis.y * cos(roll) + f.basis.x * sin(roll)
	var back := -f.basis.z
	var facing := Basis(up.cross(back), up, back)
	ride.start = Transform3D(facing, f * Vector3(offset.x, offset.y, -depth))
	var widening := 1.0 / (1.0 - depth / length) if length > depth else 1.0
	ride.end = Transform3D(facing, f * Vector3(offset.x * widening, offset.y * widening, 0.0))
	ride.start_tick = from_tick
	ride.end_tick = from_tick + maxi(1, ticks)
	# Any faster and the path would overshoot the mouth and come back
	# (see transform_at): capped just under twice its average speed (about
	# 12.5 km/s for 9.5 km in 1.5 s, under Jolt's 20 km/s limit). A shallower
	# vortex or a longer ride would cap a real exit speed: logged.
	var average := ride.start.origin.distance_to(ride.end.origin) / (ride.end_tick - ride.start_tick) \
			/ NetworkTime.ticktime
	ride.exit_speed = clampf(speed, 0.0, 1.98 * average)
	if ride.exit_speed < speed:
		Log.log(["Vortex ride: exit speed capped at %.0f m/s (was %.0f)" % [ride.exit_speed, speed]],
				Log.MessageType.WARNING)
	return ride


## How [param ship_basis] is rolled about the axis of a vortex at
## [param frame]: radians of its up from the frame's Y toward its X (for
## out_of's roll).
static func roll_in(frame: Transform3D, ship_basis: Basis) -> float:
	var up := frame.basis.orthonormalized().inverse() * ship_basis.orthonormalized().y
	return atan2(up.x, up.y)


## Whether it drives the ship at [param tick] (from start_tick, before end_tick).
func drives(tick: int) -> bool:
	return tick >= start_tick and tick < end_tick


## Where the ship is at the start of [param tick]: on a quadratic from start
## to end whose speed falls (or rises) evenly to exit_speed at the mouth.
func transform_at(tick: int) -> Transform3D:
	var span := float(end_tick - start_tick)
	var s := clampf((tick - start_tick) / span, 0.0, 1.0)
	var delta := end.origin - start.origin
	var out := _exit_relative() * span * NetworkTime.ticktime  # The end tangent, over the whole ride.
	# p(s) = start + a s + b s^2 with p(1) = end and p'(1) = out.
	var b := out - delta
	var a := delta * 2.0 - out
	return Transform3D(start.basis, start.origin + a * s + b * s * s + _carried(tick))


## Its velocity at the start of [param tick] (exit_velocity from the end on).
func velocity_at(tick: int) -> Vector3:
	var span := float(end_tick - start_tick)
	var s := clampf((tick - start_tick) / span, 0.0, 1.0)
	var delta := end.origin - start.origin
	var out := _exit_relative() * span * NetworkTime.ticktime
	return ((delta * 2.0 - out) + (out - delta) * 2.0 * s) / (span * NetworkTime.ticktime) + drift


## Its velocity out of the mouth, along its lane, carried with the vortex.
func exit_velocity() -> Vector3:
	return _exit_relative() + drift


## Its velocity out of the mouth relative to the vortex.
func _exit_relative() -> Vector3:
	var lane := end.origin - start.origin
	return (lane.normalized() if lane.length_squared() > 0.0 else -end.basis.z) * exit_speed


## How far the vortex has carried the path by [param tick].
func _carried(tick: int) -> Vector3:
	return drift * (tick - start_tick) * NetworkTime.ticktime


## For the network: plain values.
func to_data() -> Dictionary:
	return {"start_tick": start_tick, "end_tick": end_tick, "start": start, "end": end,
		"exit_speed": exit_speed, "drift": drift}


## From to_data(), or null for an empty dictionary (no ride).
static func from_data(data: Dictionary) -> VortexRide:
	if data.is_empty():
		return null
	var ride := VortexRide.new()
	ride.start_tick = data.get("start_tick", 0)
	ride.end_tick = data.get("end_tick", 0)
	ride.start = data.get("start", Transform3D())
	ride.end = data.get("end", Transform3D())
	ride.exit_speed = data.get("exit_speed", 0.0)
	ride.drift = data.get("drift", Vector3.ZERO)
	return ride
