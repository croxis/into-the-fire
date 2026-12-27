class_name VortexHazard
extends SpaceObjectComponent
## Server: what a jump point's open vortex does to ships (owner, 2026-12-03).
## A ship may enter only through the mouth. Touching the wall anywhere (rim,
## sides, back) destroys it; a ship deep enough in reaches the transition and
## goes to hyperspace (JumpEntrance), through an entry vortex only (JumpVortex:
## nobody goes into hyperspace through a blue exit).
##
## The vortex is a cone checked by maths, not Jolt shapes: its mouth is an
## ellipse (mouth_width across X, mouth_height along Y) centred on the jump
## point's origin, narrowing to a point [member length] metres along its -Z.
## A ship counts as a sphere of its visual_radius. Ships are checked each tick
## from where they were the tick before, so a fast ship can't pass through the
## wall between ticks: going in or out anywhere but the mouth is a crossing.
##
## The wall and the transition work only while fully open
## (VortexTimeline.is_open); opening is harmless. While it collapses (closing,
## whether its maker closed it or was destroyed) every ship partway or fully in
## it is destroyed (owner, 2026-12-03): one that has not reached the transition
## doesn't make it out.

## Radius of the mouth across its X, metres (the gate's vortex fully open).
@export var mouth_width := 2310.0
## Radius of the mouth along its Y, metres.
@export var mouth_height := 3450.0
## From the mouth to the cone's point, metres.
@export var length := 13330.0
## How far in from the mouth a ship goes to hyperspace (owner: about 9.5 km).
@export var transition_depth := 9500.0

var _last := {}  # Ship's instance ID -> where it was last tick, in our frame.


func _ready() -> void:
	if multiplayer.is_server():
		NetworkTime.on_tick.connect(_on_tick)


func _on_tick(_delta: float, tick: int) -> void:
	if System.steps_at(self, tick) > 0:  # Between long steps the vortex would drift past ships that stand still.
		server_tick(tick)


## Server, each tick: checks every ship in the system against the vortex.
func server_tick(tick: int) -> void:
	var timeline: VortexTimeline = object.get_component(VortexTimeline) if object else null
	var system := System.find_for(self)
	if timeline and system and is_collapsing(timeline, tick):
		_last.clear()
		for ship in occupants():
			_destroy(ship, "was caught in the collapsing jump vortex")
		return
	if timeline == null or system == null or not timeline.is_open(tick):
		_last.clear()
		return
	var seen := {}
	var to_point := frame_at(tick).affine_inverse()
	for ship in system.get_ships():
		if ship.is_queued_for_deletion():
			continue
		var id := ship.get_instance_id()
		var here := to_point * ship.rides.position_at_tick_start(tick)
		var before: Variant = _last.get(id)
		seen[id] = here
		if wall_distance(here) < ship.visual_radius():
			_destroy(ship, "touched the jump vortex")
		elif before != null and is_inside(before) != is_inside(here) and not through_mouth(before, here):
			_destroy(ship, "flew through the jump vortex's wall")
		elif is_inside(here) and _depth(here) >= transition_depth and _is_entry():
			var entrance: JumpEntrance = object.get_component(JumpEntrance)
			if entrance:
				entrance.enter(ship, tick)
	_last = seen


## Whether [param timeline] is closing at [param tick] (started, not finished).
## Every ship partway or fully in it then is destroyed, as is any that flies in
## before it has closed (owner, 2026-12-03 and 2026-12-05).
static func is_collapsing(timeline: VortexTimeline, tick: int) -> bool:
	return timeline.target == TimedEffect.Target.CLOSED and timeline.since_tick >= 0 \
			and not timeline.is_closed(tick)


## The ships partway or fully in it (whatever it's doing).
func occupants() -> Array[Ship]:
	var out: Array[Ship] = []
	var system := System.find_for(self)
	if system == null:
		return out
	for ship in system.get_ships():
		if not ship.is_queued_for_deletion() and in_reach(local_of(ship), ship.visual_radius()):
			out.append(ship)
	return out


## Whether a ship of [param radius] at [param local] (in the jump point's frame)
## is in the vortex: inside the cone, or partway in through the mouth.
func in_reach(local: Vector3, radius: float) -> bool:
	var d := _depth(local)
	return is_inside(local) or (d < 0.0 and d > -radius
			and Vector2(local.x, local.y).length() < _mouth_radius_toward(local))


## Whether [param local] (in the jump point's frame) is inside the cone.
func is_inside(local: Vector3) -> bool:
	var d := _depth(local)
	if d < 0.0 or d > length:
		return false
	return Vector2(local.x, local.y).length() < _mouth_radius_toward(local) * (1.0 - d / length)


## How far [param local] is from the cone's wall, inside or out, metres. In
## the plane through the axis and the point the wall is a line from the rim to
## the cone's point; this is the distance to that segment. Exact for a round
## mouth; with an elliptical one the true distance can be a little shorter, so
## a ship may graze the wall slightly before this says it touches.
func wall_distance(local: Vector3) -> float:
	var at := Vector2(Vector2(local.x, local.y).length(), _depth(local))
	var rim := Vector2(_mouth_radius_toward(local), 0.0)
	return at.distance_to(Geometry2D.get_closest_point_to_segment(at, rim, Vector2(0.0, length)))


## Whether going from [param from] to [param to] passes through the mouth.
func through_mouth(from: Vector3, to: Vector3) -> bool:
	var a := _depth(from)
	var b := _depth(to)
	if (a < 0.0) == (b < 0.0):
		return false
	var at := from.lerp(to, a / (a - b))
	return Vector2(at.x, at.y).length() < _mouth_radius_toward(at)


## Whether a ship that was at world [param from] and is now at world
## [param to] has just come in through the mouth of this entry vortex, fully
## open at [param tick], [param ticks] after the last check: it starts riding in then (EntryRide, Ship.rides.check_entry).
func crossed_mouth(from: Vector3, to: Vector3, tick: int, ticks := 1) -> bool:
	var timeline: VortexTimeline = object.get_component(VortexTimeline) if object else null
	if timeline == null or not timeline.is_open(tick) or not _is_entry():
		return false
	# Each where the vortex was then: on rails it moves 37.6 m a tick beside B5.
	var a := frame_at(tick - ticks).affine_inverse() * from
	var b := frame_at(tick).affine_inverse() * to
	return is_inside(b) and through_mouth(a, b)


## Where the vortex is at the start of this machine's [param tick], when ships
## are where the last step left them. On rails (a gate's, owner 2026-12-07)
## that is its body's place then; it may already be placed for the tick's end
## (OrbitRails runs in on_tick too), one tick's drift on. Otherwise where it is.
func frame_at(tick: int) -> Transform3D:
	var rails := object.get_component(OrbitRails) as OrbitRails if object else null
	if rails and rails.is_active():
		return rails.transform_after(rails.tick_here(tick) - 1)
	return object.global_transform if object else Transform3D()


## The mouth's radius in the direction of [param local] from the axis (an
## ellipse's radius at that angle).
func mouth_radius_toward(local: Vector3) -> float:
	return _mouth_radius_toward(local)


func _mouth_radius_toward(local: Vector3) -> float:
	var across := Vector2(local.x, local.y)
	if across.length_squared() < 0.000001:
		return minf(mouth_width, mouth_height)
	var dir := across.normalized()
	return mouth_width * mouth_height / sqrt(pow(mouth_height * dir.x, 2) + pow(mouth_width * dir.y, 2))


## Whether ships go into hyperspace through it (a yellow entry, not a blue exit).
func _is_entry() -> bool:
	var vortex: JumpVortex = object.get_component(JumpVortex) if object else null
	return vortex == null or vortex.is_entry()


func _depth(local: Vector3) -> float:
	return -local.z


## Where [param ship] is in the vortex's frame now (frame_at this tick).
func local_of(ship: Ship) -> Vector3:
	return frame_at(NetworkTime.tick).affine_inverse() * ship.rides.position_at_tick_start(NetworkTime.tick)


func _destroy(ship: Ship, why: String) -> void:
	Log.log(["Ship ", ship.name, " ", why], Log.MessageType.INFO)
	ship.destroy()
