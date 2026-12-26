class_name FrameShift
extends RefCounted
## Client: draws a remote ship relative to the body it moves with (star systems
## 2c; owner 2026-12-06: frame-relative drawing).
##
## Remote ships are drawn from snapshots at server tick `at`, about 100 ms plus
## the latency in the past (SnapshotClock), while bodies on rails (Babylon 5)
## are where this machine shows them now (Galaxy.rails_tick): later, and on the
## pilot's client the predicted tick. B5 moves 37.6 m a tick, so a fighter
## flying beside it was drawn 500-700 m behind it. Drawn at its offset from its
## reference body at `at`, put where that body is shown now, it sits beside B5
## again: shift() is that body's move from `at` to the shown tick.
##
## The body is the one "stopped" means at the ship (Ephemeris.reference_body_at:
## B5 within 300 km, a jump gate within 100 km, else the moon or planet whose
## SOI it is in). Leaving a body outward waits until LEAVE_FACTOR x its reach,
## so a ship on the edge doesn't flicker between two; and a change of body
## blends the shift over BLEND_TICKS, since two bodies' shifts differ by
## hundreds of metres (owner 2026-12-06).

## How far past a body's reach (its reference frame, or SOI) a ship stays with
## it when leaving outward.
const LEAVE_FACTOR := 1.1
## Ticks a change of body blends over (1 s).
const BLEND_TICKS := 60

## The body this ship is drawn relative to, or empty before the first shift.
var body: StringName
## The shift it was drawn with when its body last changed: the blend starts
## there (a second change mid-blend starts from where that blend had got to).
var _from_shift := Vector3.ZERO
var _last_shift := Vector3.ZERO
var _changed_at := -BLEND_TICKS


## Where to move the ship's snapshot state, at [param position] at server tick
## [param at], so it is drawn relative to its body as shown at server tick
## [param shown]; [param now] is this machine's tick (the blend's pace).
func shift(ephemeris: Ephemeris, position: Vector3, at: float, shown: float, now: int) -> Vector3:
	if ephemeris == null or not ephemeris.valid:
		return Vector3.ZERO
	_choose(ephemeris, position, System.seconds_at(at), now)
	var to := body_shift(ephemeris, body, at, shown)
	var u := float(now - _changed_at) / BLEND_TICKS
	_last_shift = to if u >= 1.0 else _from_shift.lerp(to, clampf(u, 0.0, 1.0))
	return _last_shift


## The change in velocity to go with shift(): the body's, from [param at] to
## [param shown] (no blend: a few cm/s at most).
func velocity_shift(ephemeris: Ephemeris, at: float, shown: float) -> Vector3:
	if ephemeris == null or not ephemeris.valid or body == &"":
		return Vector3.ZERO
	return ephemeris.velocity_of(body, System.seconds_at(shown)) \
			- ephemeris.velocity_of(body, System.seconds_at(at))


## How far [param id] moves from server tick [param from] to [param to].
static func body_shift(ephemeris: Ephemeris, id: StringName, from: float, to: float) -> Vector3:
	return ephemeris.position_of(id, System.seconds_at(to)) \
			- ephemeris.position_of(id, System.seconds_at(from))


func _choose(ephemeris: Ephemeris, position: Vector3, t: float, now: int) -> void:
	var found := choose_body(ephemeris, body, position, t)
	if found == body:
		return
	_from_shift = _last_shift
	# Its first body is taken whole: nothing to blend from.
	_changed_at = now if body != &"" else now - BLEND_TICKS
	body = found


## The body a ship at [param position] (time [param t], seconds) goes with,
## having gone with [param current] (empty: none yet): the one "stopped" means
## there (Ephemeris.reference_body_at), except that leaving [param current]
## outward waits until LEAVE_FACTOR x its reach, so a ship on the edge doesn't
## flicker between two. Still inside its reach, a nearer body's frame takes it at
## once (from a gate's frame to the station it rides, which moves the same).
## Drawing (FrameShift) and flight assist (ShipReference) both choose so.
static func choose_body(ephemeris: Ephemeris, current: StringName, position: Vector3, t: float) -> StringName:
	var found := ephemeris.reference_body_at(position, t)
	if found == current or current == &"":
		return found
	var distance := position.distance_to(ephemeris.position_of(current, t))
	var reach := _reach(ephemeris, current)
	if _is_ancestor(ephemeris, found, current) and distance >= reach and distance < reach * LEAVE_FACTOR:
		return current  # Leaving outward, but only just: stay with it a little longer.
	return found


## A body's reach for a ship: its reference frame where it has one, else its SOI.
static func _reach(ephemeris: Ephemeris, id: StringName) -> float:
	var b := ephemeris.system.find(id)
	if b and b.reference_radius_km > 0.0:
		return b.reference_radius_km * 1000.0
	return ephemeris.soi_radius_of(id)


## True when [param ancestor] is [param id]'s parent, grandparent, ...
static func _is_ancestor(ephemeris: Ephemeris, ancestor: StringName, id: StringName) -> bool:
	var b := ephemeris.system.find(id)
	while b and b.parent_id != &"":
		if b.parent_id == ancestor:
			return true
		b = ephemeris.system.find(b.parent_id)
	return false
