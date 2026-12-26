class_name ShipReference
extends RefCounted
## What "stopped" means for one ship: the velocity of the body it moves with
## (star systems step 4). Flight assist brakes to it, NPC pilots hold to it and
## the HUD shows speed relative to it, so a fighter beside Babylon 5 is
## "stopped" while moving 2,257 m/s round Epsilon III with it.
##
## The body is FrameShift.choose_body's: B5 within its 300 km frame (a jump gate
## within its 100 km one, nearest wins), else the moon or planet whose SOI the
## ship is in, leaving outward at 1.1 x its reach.
## A change of body eases "stopped" over EASE_TICKS, so assist's burn ramps up
## instead of kicking (owner, 2026-12-06): the two velocities can differ by
## kilometres a second.
##
## Ticks are this machine's (the pilot's client numbers its input so, and its
## replays ask with them); the caller turns them into Ephemeris seconds
## (Ship.reference_velocity). The body is chosen on live ticks only (update),
## so replays use the same choice.

## Ticks a change of body eases over (3 s).
const EASE_TICKS := 180

## The body, or empty in a system without bodies (or before the first update).
var body: StringName
var _from_velocity := Vector3.ZERO
var _changed_at := -EASE_TICKS


## Live tick [param tick]: chooses the body for a ship at [param position]
## at [param t] (Ephemeris seconds).
func update(ephemeris: Ephemeris, position: Vector3, t: float, tick: int) -> void:
	if ephemeris == null or not ephemeris.valid:
		body = &""
		return
	var found := FrameShift.choose_body(ephemeris, body, position, t)
	if found == body:
		return
	if body != &"":
		_from_velocity = velocity_at(ephemeris, tick, t)  # Ease on from where it was.
		_changed_at = tick
	body = found


## "Stopped" at this machine's [param tick], [param t] in Ephemeris seconds.
## Zero without a body.
func velocity_at(ephemeris: Ephemeris, tick: int, t: float) -> Vector3:
	if body == &"" or ephemeris == null or not ephemeris.valid:
		return Vector3.ZERO
	var to := ephemeris.velocity_of(body, t)
	var u := float(tick - _changed_at) / EASE_TICKS
	return to if u >= 1.0 else _from_velocity.lerp(to, clampf(u, 0.0, 1.0))
