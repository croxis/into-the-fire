class_name VortexEntry
extends Manoeuvre
## Into an open jump vortex by its mouth, clear of its wall and rim, alone or beside
## another ship (AiPilot.thread_vortex).

## In the vortex's frame (mouth at its origin, the cone along -Z), relative to it. It goes in
## at ENTRY_SPEED once within LINED_UP of the axis and drifting off it slower
## than LINED_UP_DRIFT (from further out than STAGE, faster, slowing to
## ENTRY_SPEED by STAGE); until then it closes on the axis no nearer the mouth's
## plane than STAGE (it holds there if it gets that close first). Behind the
## plane it first moves out to ROUND_CLEARANCE beyond the rim, then forward.
## The safe window (VortexApproach.window) is about 1.2 km across a Starfury,
## so these leave room for a slow turn.
const ENTRY_SPEED := 150.0
const LINED_UP := 300.0
const LINED_UP_DRIFT := 15.0
const STAGE := 1500.0
const ROUND_CLEARANCE := 1000.0
## A gate closes its unused vortex, and that destroys a ship partway in: it goes in
## only if it can be through the mouth this long before (s).
const ENTRY_MARGIN := 3.0
## How far ahead VortexApproach.predict looks, besides the time to stop, s.
const LOOKAHEAD := 3.0
## Going in off the axis: no further from it than this share of the mouth's shorter half-width.
const LANE_SHARE := 0.6

var _point: WeakRef  # The jump point whose mouth it goes in by.
var _maker: WeakRef = null  # The gate (or ship) that opened it.
var _stage := Vector3.ZERO  # Its STAGE point in the maker's anchor frame.
var _beside: WeakRef = null  # The ship it goes in beside, or null.
var _place := 0  # Beside a ship: which place (Formation.offset).
var _lane := Vector2.INF  # Off the axis: where on the mouth; beside a ship, kept once that is through.
var _aside := Vector2.INF  # Beside a ship: its lane from that ship, across the mouth.


## Into [param into], beside [param beside] at [param place], or, that null, in at
## [param lane] of its mouth (INF: on the axis).
func _init(into: SpaceObject, beside: Ship, place: int, lane: Vector2) -> void:
	_point = weakref(into)
	_beside = weakref(beside) if beside else null
	_place = place
	_lane = lane
	var timeline := into.get_component(VortexTimeline) as VortexTimeline
	var maker := timeline.maker() if timeline else null
	# The exit's entry in hyperspace was made by a gate in another system: no
	# holding beside that gate (hold_outside holds where the ship is).
	if maker and System.find_for(maker) != System.find_for(into):
		maker = null
	_maker = weakref(maker) if maker else null
	if maker:
		_stage = PatrolRoute.anchor_frame(maker).affine_inverse() \
				* (into.global_transform.orthonormalized() * (Vector3(lane.x, lane.y, STAGE) \
				if lane.is_finite() else Vector3(0.0, 0.0, STAGE)))


## The jump point, or null once it has gone.
func point() -> SpaceObject:
	var p: SpaceObject = _point.get_ref()
	return p if p and p.is_inside_tree() and not p.is_queued_for_deletion() else null


## Whether it goes in beside a ship, that one through or not.
func is_beside() -> bool:
	return _beside != null


func keeps_out_of_vortices() -> bool:
	return false


## Has [param pilot] hold at the STAGE point instead, moving with the gate that made the
## vortex, or, that gone too, where [param ship] is.
func hold_outside(pilot: AiPilot, ship: Ship) -> void:
	var maker: Node3D = _maker.get_ref() if _maker else null
	if maker and maker.is_inside_tree() and not maker.is_queued_for_deletion():
		var route: Array[Vector3] = [_stage]
		pilot.follow(route, false, maker)
	else:
		pilot.fly_to(ship.global_position)


## Where on [param point]'s mouth a pilot's place [param from] is straight in front
## of, well inside the mouth; INF (the axis) for a place that isn't in front of it.
static func lane_ahead(point: SpaceObject, from: Vector3) -> Vector2:
	var hazard := point.get_component(VortexHazard) as VortexHazard
	var place := point.global_transform.orthonormalized().affine_inverse() * from
	var across := Vector2(place.x, place.y)
	if hazard == null or place.z < STAGE \
			or across.length() > minf(hazard.mouth_width, hazard.mouth_height) * LANE_SHARE:
		return Vector2.INF
	return across


## The velocity it wants relative to the vortex, worked out in the vortex's frame, then
## thrust and turn toward it as for a route.
func steer(ship: Ship) -> Array[Vector3]:
	var into := point()
	if into == null:
		return super(ship)
	var hazard := into.get_component(VortexHazard) as VortexHazard
	var timeline := into.get_component(VortexTimeline) as VortexTimeline
	if hazard == null:
		return [Vector3.ZERO, Vector3.ZERO]
	var tick := NetworkTime.tick
	var frame := hazard.frame_at(tick).orthonormalized()
	var vortex_velocity := OrbitRails.velocity_of(into, tick)
	var local := frame.affine_inverse() * ship.global_position
	var relative := frame.basis.inverse() * (ship.linear_velocity - vortex_velocity)
	var a := Steering.accelerations(ship)
	var brake := Steering.planned_brake(a)
	var open := timeline != null and timeline.is_open(tick)
	var first := _going_in_first(ship)
	if open and first:
		# That one going in keeps it open for another while: enough if it is in time.
		var with := Steering.accelerations(first)
		open = _in_time(timeline, -(frame.affine_inverse() * first.global_position).z,
				-(frame.basis.inverse() * (first.motion_velocity() - vortex_velocity)).z,
				with.forward, Steering.planned_brake(with), tick)
	elif open:
		open = _in_time(timeline, -local.z, -relative.z, a.forward, brake, tick)
	var lead := _keep_lane(ship, hazard, frame, vortex_velocity, local.z)
	var wanted := wanted_velocity(hazard, local, relative, ship.visual_radius(), brake, open,
			_lane if _lane.is_finite() else Vector2.ZERO, lead.z, Vector2(lead.x, lead.y))
	var velocity := frame.basis * wanted + vortex_velocity
	if first and (not open or local.z > STAGE * 0.5):
		# Waiting, backing off or still crossing to its lane; not near the mouth, where it could push
		# it at the walls. One caught crossing when the vortex opened passed 33 m from its charge.
		velocity += Formation.apart(ship, first, velocity, true)
	var change := velocity - ship.linear_velocity
	# Nose down the axis once the change is small: its main engines face the way in.
	if _holds_nose(ship, a, local, frame.basis.inverse() * change):
		return [Steering.throttle_toward(ship.global_basis.orthonormalized().transposed() * change, a),
				Steering.turn_toward(ship, ship.global_basis.orthonormalized().transposed(), Vector3.ZERO, -frame.basis.z)]
	return Steering.toward(ship, change, -frame.basis.z)


## Whether [param ship], at [param local] in front of the mouth, keeps its nose down the axis
## as it corrects [param change] (the vortex's frame): it is about in its lane, and slides so
## little that its side jets see to it. Turned toward each drift over SETTLE_SPEED, a cargo
## shuttle tumbled on one approach in five, slid 400 m off the axis, and its escorts missed
## the vortex after it (2026-12-26).
func _holds_nose(ship: Ship, a: Dictionary, local: Vector3, change: Vector3) -> bool:
	var lane := _lane if _lane.is_finite() else Vector2.ZERO
	return Steering.stops_any_way(a) and local.z > ship.visual_radius() + VortexApproach.MARGIN \
			and Vector2(local.x, local.y).distance_to(lane) < LINED_UP * 1.5 \
			and Vector2(change.x, change.y).length() < LINED_UP_DRIFT


## The ship [param ship] goes in beside, or null: none, or that one is through, or being
## taken in.
func _going_in_first(ship: Ship) -> Ship:
	var lead: Ship = _beside.get_ref() if _beside else null
	if lead == null or lead.is_queued_for_deletion() or lead.rides.entry \
			or System.find_for(lead) != System.find_for(ship):
		return null
	return lead


## Going in beside a ship: moves _lane along with that ship's place in front of the mouth, and returns how fast (m/s) that ship slides across it (x, y), and in z the
## most speed inward that keeps this one, [param depth] in front of it, behind that ship:
## INF with nobody beside it, or once that one is through.
func _keep_lane(ship: Ship, hazard: VortexHazard, frame: Transform3D, vortex_velocity: Vector3,
		depth: float) -> Vector3:
	var lead := _going_in_first(ship)
	if lead == null:
		return Vector3(0.0, 0.0, INF)
	var there := frame.affine_inverse() * lead.global_position
	var offset := Formation.offset_beside(ship, lead, _place)
	if not _aside.is_finite():
		# Which side, once: the formation swings round as that ship slides onto the axis.
		var turned := frame.basis.inverse() * (Formation.frame(lead) * Vector3(offset.x, 0.0, 0.0))
		_aside = Vector2(turned.x, turned.y)
		# It faces along the mouth, say: one to each side of it all the same.
		if _aside.length() < absf(offset.x) * 0.5:
			_aside = Vector2(offset.x, 0.0)
		_aside = _aside.normalized() * offset.length()
	# Well inside the safe window (an ellipse), however big they are.
	_lane = (Vector2(there.x, there.y) + _aside).limit_length(
			minf(hazard.mouth_width, hazard.mouth_height) * LANE_SHARE)
	var behind := depth - (there.z + offset.z)
	var moving := frame.basis.inverse() * (lead.motion_velocity() - vortex_velocity)
	return Vector3(moving.x, moving.y, maxf(0.0, -moving.z + behind * Steering.APPROACH_RATE))


## Whether a ship still outside the mouth of [param timeline]'s vortex, at [param depth]
## (negative: in front) and closing at [param closing], gets in before its gate closes
## it. Too close to stop, it need only make it; else with ENTRY_MARGIN to spare.
static func _in_time(timeline: VortexTimeline, depth: float, closing: float, forward: float, brake: float,
		tick: int) -> bool:
	var maker := timeline.maker()
	var control := maker.get_component(JumpGateControl) as JumpGateControl if maker else null
	if control == null or depth >= 0.0:
		return true
	var stops := closing <= 0.0 or closing * closing < 2.0 * brake * -depth
	return seconds_to_mouth(-depth, closing, forward, brake) + (ENTRY_MARGIN if stops else 0.0) \
			< control.closes_in(tick)


## About how long a ship lined up [param distance] in front of a mouth takes to go in
## (s), closing at [param closing] now, by the speeds wanted_velocity asks for. INF when
## over a minute.
static func seconds_to_mouth(distance: float, closing: float, forward: float, brake: float) -> float:
	const STEP := 0.5
	var t := 0.0
	var speed := closing
	while distance > 0.0:
		speed = minf(speed + forward * STEP, _entry_speed(distance, brake))
		distance -= speed * STEP
		t += STEP
		if t > 60.0:
			return INF
	return t


## In at ENTRY_SPEED from STAGE; further out (a hyperspace exit opens as a
## ship comes within 15 km of its beacon) as fast as it can still slow to
## that by STAGE, rather than crawl the whole way (above CRUISE_SPEED there:
## the zone's speed limit still holds).
static func _entry_speed(distance: float, brake: float) -> float:
	return sqrt(ENTRY_SPEED * ENTRY_SPEED + 2.0 * brake * maxf(distance - STAGE, 0.0))


## The velocity a ship of [param radius] at [param local] moving at
## [param relative] (the vortex's frame, relative to it) wants, threading the
## mouth of [param hazard]'s vortex, planning to stop at [param brake] m/s².
## In only when [param open] (fully open) and lined up, and only while
## VortexApproach.predict sees no wall and a crossing inside the safe window.
## [param lane]: where on the mouth it goes in, off the axis, itself sliding across it at
## [param slide]. [param most]: no faster in.
static func wanted_velocity(hazard: VortexHazard, local: Vector3, relative: Vector3, radius: float,
		brake: float, open: bool, lane := Vector2.ZERO, most := INF,
		slide := Vector2.ZERO) -> Vector3:
	if hazard.is_inside(local):
		# Open, its entry ride takes it at once; not open, braking can't take it
		# back out through the mouth in time: either way, no thrust.
		return relative
	var across := Vector2(local.x, local.y)
	var off := across.length()
	var side := across / off if off > 1.0 else Vector2.RIGHT
	var to_lane := across - lane
	var off_lane := to_lane.length()
	var speed := relative.length()
	var look := VortexApproach.predict(hazard, local, relative, radius,
			LOOKAHEAD + speed / maxf(brake, 0.1))
	if local.z < 0.0 or (local.z < radius + VortexApproach.MARGIN and off_lane >= LINED_UP):
		# Behind the mouth, or level with it off the axis: out beyond the rim,
		# then forward to STAGE, never across the cone. (On the axis this close
		# it is going in: on.)
		var clear := maxf(hazard.mouth_width, hazard.mouth_height) + radius + ROUND_CLEARANCE
		if off < clear - 50.0:
			return Vector3(side.x, side.y, 0.0) * Steering.closing_speed(clear - off, brake)
		return Vector3(0.0, 0.0, Steering.closing_speed(STAGE - local.z, brake))
	# In front: onto the axis (or its lane), then in.
	# Near the axis gently, under LINED_UP_DRIFT, so closing on it doesn't
	# itself count as drifting off it.
	var side_of_lane := to_lane / off_lane if off_lane > 1.0 else Vector2.RIGHT
	var lateral := -side_of_lane * (Steering.closing_speed(off_lane, brake) if off_lane > LINED_UP \
			else off_lane / LINED_UP * LINED_UP_DRIFT * 0.5) + slide
	var drift := (Vector2(relative.x, relative.y) - slide).length()  # Off its lane, as that moves.
	var lined_up := off_lane < LINED_UP and drift < LINED_UP_DRIFT
	# Already on its way in: a little more slack, so it doesn't stop and start.
	if relative.z < -ENTRY_SPEED * 0.5:
		lined_up = off_lane < LINED_UP * 1.5 and drift < LINED_UP_DRIFT * 2.0
	var bad_way: bool = look.wall < INF or (look.crosses < INF and not look.safe)
	if open and lined_up and not bad_way:
		return Vector3(lateral.x, lateral.y, -minf(_entry_speed(local.z, brake), most))
	# Not going in (yet): no nearer the mouth than STAGE, stopping there in time.
	var inward := -Steering.closing_speed(local.z - STAGE, brake)
	return Vector3(lateral.x, lateral.y, inward)
