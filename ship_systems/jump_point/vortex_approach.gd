class_name VortexApproach
extends RefCounted
## Where a ship flying straight on will meet a jump vortex: through its mouth
## (safely or not) or into its wall (owner, 2026-12-05: pilots, player and NPC,
## must know to avoid the walls). Pure maths on VortexHazard's cone, no
## rendering: the pilot's HUD (VortexCue) draws it, NPC pilots can steer by it.
##
## Inside the mouth a ship is safe: crossing a yellow mouth starts its ride in,
## which keeps it off the wall. So all that matters is where it crosses the
## mouth's plane, and whether it touches the wall first. The wall kills a ship
## whose middle comes within its radius (VortexHazard.wall_distance), so the
## safe window is the mouth inset by the ship's radius plus [constant MARGIN].
##
## Straight on means at its current velocity, without its thrust or the
## vortex's pull (no pull outside the cone). Like the lead indicator, it is
## worked out again each frame, so a turn shows at once.

## Kept clear of the rim on top of the ship's own radius, metres: a ship
## crossing this close is warned, not killed.
const MARGIN := 50.0
## Sphere tracing gives up after this many steps (a path skimming the wall),
## and then counts the wall as touched where it stopped: better a false alarm.
const MAX_STEPS := 64
## Closer to the wall than this beyond the radius counts as touching it, metres.
const TOUCH := 0.5


## A ship at [param local] moving at [param velocity] (both in the jump point's
## frame: the mouth's middle at the origin, the cone along -Z), of
## [param radius], against [param hazard], looking [param horizon] seconds on.
## {
##   inside: already in the cone (its ride's business, not the pilot's),
##   crosses: seconds until it crosses the mouth's plane going in, or INF,
##   at: where (local, z = 0), or Vector3.INF,
##   safe: it crosses inside the safe window, wall untouched,
##   wall: seconds until it touches the wall, or INF.
## }
static func predict(hazard: VortexHazard, local: Vector3, velocity: Vector3, radius: float,
		horizon: float) -> Dictionary:
	var out := {"inside": hazard.is_inside(local), "crosses": INF, "at": Vector3.INF, "safe": false,
			"wall": INF}
	if out.inside:
		return out
	var speed := velocity.length()
	# Going in through the mouth: from in front of it (z > 0), moving along -Z.
	var cross := INF
	if local.z >= 0.0 and velocity.z < 0.0:
		cross = local.z / -velocity.z
	var until := minf(horizon, cross)
	if speed > 0.001:
		out.wall = _trace(hazard, local, velocity / speed, speed, radius, until)
	if cross <= horizon:
		var at := local + velocity * cross
		at.z = 0.0
		out.crosses = cross
		out.at = at
		out.safe = out.wall == INF and in_window(hazard, at, radius)
	return out


## Whether [param at] (local, on the mouth's plane) is inside the safe window
## for a ship of [param radius].
static func in_window(hazard: VortexHazard, at: Vector3, radius: float) -> bool:
	var half := window(hazard, radius)
	if half.x <= 0.0 or half.y <= 0.0:
		return false
	return pow(at.x / half.x, 2) + pow(at.y / half.y, 2) < 1.0


## The safe window's half-widths, metres: x across, y up (an ellipse). The
## mouth inset by [param radius] + MARGIN measured from the slanted wall, so a
## little more than that across the plane.
static func window(hazard: VortexHazard, radius: float) -> Vector2:
	var inset := radius + MARGIN
	return Vector2(
		hazard.mouth_width - inset * _slant(hazard.mouth_width, hazard.length),
		hazard.mouth_height - inset * _slant(hazard.mouth_height, hazard.length))


## How much further across the mouth's plane than from the wall: the wall
## leans in from a rim [param rim] out to the point [param length] deep.
static func _slant(rim: float, length: float) -> float:
	return Vector2(rim, length).length() / length


## Seconds until a ship of [param radius] from [param from] along
## [param direction] at [param speed] touches the wall, within [param seconds];
## INF if it doesn't. Sphere tracing: wall_distance is (nearly) the distance to
## the wall, so the ship can move that far, less its radius, without touching it.
static func _trace(hazard: VortexHazard, from: Vector3, direction: Vector3, speed: float,
		radius: float, seconds: float) -> float:
	var reach := speed * seconds if seconds < INF else INF
	var s := 0.0
	for i in MAX_STEPS:
		var clear := hazard.wall_distance(from + direction * s) - radius
		if clear < TOUCH:
			return s / speed
		s += clear
		if s > reach:
			return INF
	return s / speed
