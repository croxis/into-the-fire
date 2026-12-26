class_name Ephemeris
extends RefCounted
## Answers where a [CelestialSystem]'s bodies are at a given time, in the
## system's frame: origin at the root (its star), Godot axes (Y up), metres.
##
## Pass time as seconds since the system's epoch, worked out from a tick
## (tick / ticks per second), never summed from frame times, so every peer gets
## the same answer. Bodies are computed only when asked, and kept until the
## time changes: a moon nobody asks about costs nothing.
##
## Ships use patched-conic gravity: they feel only the body whose sphere of
## influence (SOI) they are in, plus that body's own acceleration on its rails,
## so they move with it. "Stopped" means moving with that body, or with a
## station or gate when inside its reference frame.

var system: CelestialSystem
## False when the system failed [method CelestialSystem.validate]: every query
## then answers as if the system were empty (zero vectors, no SOI body).
var valid := false

var _by_id: Dictionary[StringName, CelestialBody] = {}
var _children: Dictionary[StringName, Array] = {}
var _root: CelestialBody
var _soi_radii: Dictionary[StringName, float] = {}
var _time := NAN
var _states: Dictionary[StringName, Kepler.State] = {}
var _accelerations: Dictionary[StringName, Vector3] = {}
# The time before, kept too: callers often alternate two times (a client
# drawing ships relative to bodies then and now), which would recompute every
# body each call.
var _other_time := NAN
var _other_states: Dictionary[StringName, Kepler.State] = {}
var _other_accelerations: Dictionary[StringName, Vector3] = {}
# soi_body_at's last question and answer: a ship asks twice a tick from the same
# place, for its reference body and for gravity. Only for exactly the same place
# and time, so a replay's other places and ticks are worked out as ever.
var _soi_position := Vector3.ZERO
var _soi_time := NAN
var _soi_body: StringName


func _init(p_system: CelestialSystem) -> void:
	system = p_system
	var problems := system.validate()
	for problem in problems:
		push_error("CelestialSystem: " + problem)
	valid = problems.is_empty()
	if not valid:
		return
	for body in system.bodies:
		_by_id[body.id] = body
		if body.parent_id == &"":
			_root = body
		else:
			if not _children.has(body.parent_id):
				_children[body.parent_id] = []
			_children[body.parent_id].append(body)
	for body in system.bodies:
		_soi_radii[body.id] = _compute_soi_radius(body)


func position_of(id: StringName, t: float) -> Vector3:
	return _state(id, t).position


func velocity_of(id: StringName, t: float) -> Vector3:
	return _state(id, t).velocity


## How the body is turned at [param t], for drawing: [member CelestialBody.tidal_lock]
## faces its -Z at its parent with +Y along the orbit's normal (the way it moves, by the
## right-hand rule), so it turns once per orbit. The orbit's own plane, so a held body (time_scale 0)
## is turned too, though it never turns. Any other body turns once per
## [member CelestialBody.day_hours] about its axis, leaned by axial_tilt_degrees; at t = 0
## its -Z is the system's, before the lean.
func orientation_of(id: StringName, t: float) -> Basis:
	if not valid:
		return Basis.IDENTITY
	var body := _by_id[id]
	if not body.tidal_lock or body.parent_id == &"" or body.orbit == null:
		return _spin(body, t)
	var local := Kepler.state_at(body.orbit, _by_id[body.parent_id].gm(), t * body.time_scale)
	var away := local.position.normalized()  # Parent to body: the body's +Z.
	var up := local.position.cross(local.velocity).normalized()
	return Basis(up.cross(away), up, away)


## Turned about its own axis first, then leaned: the other way round, the axis
## itself would go round (a wobble).
static func _spin(body: CelestialBody, t: float) -> Basis:
	var turned := Basis.IDENTITY
	if body.day_hours != 0.0:
		var day := body.day_hours * 3600.0
		turned = Basis(Vector3.UP, TAU * fposmod(t / day, 1.0))
	if body.axial_tilt_degrees == 0.0:
		return turned
	return Basis(Vector3.BACK, deg_to_rad(body.axial_tilt_degrees)) * turned


## The body's acceleration along its rails (its parent's pull, plus the
## parent's own acceleration), in m/s².
func acceleration_of(id: StringName, t: float) -> Vector3:
	if not valid:
		return Vector3.ZERO
	_use_time(t)
	if _accelerations.has(id):
		return _accelerations[id]
	var body := _by_id[id]
	var result := Vector3.ZERO
	if body.parent_id != &"" and body.orbit != null and body.time_scale != 0.0:
		var parent := _by_id[body.parent_id]
		var offset := position_of(id, t) - position_of(body.parent_id, t)
		var r := offset.length()
		# Rails running s times faster accelerate s² times harder.
		result = -offset / (r * r * r) * parent.gm() * body.time_scale * body.time_scale
		result += acceleration_of(body.parent_id, t)
	elif body.parent_id != &"":
		result = acceleration_of(body.parent_id, t)
	_accelerations[id] = result
	return result


## One orbit of the body round its parent, in seconds of game time; INF for
## the root, a held body or one riding at an offset.
func period_of(id: StringName) -> float:
	if not valid:
		return INF
	var body := _by_id[id]
	if body.parent_id == &"" or body.orbit == null or body.time_scale == 0.0:
		return INF
	var a := body.orbit.semi_major_axis_m()
	return Kepler.period(_by_id[body.parent_id].gm(), a) / absf(body.time_scale)


## Radius of the body's sphere of influence in metres: INF for the root, 0 for
## a massless body.
func soi_radius_of(id: StringName) -> float:
	return _soi_radii.get(id, 0.0)


## The innermost body whose sphere of influence holds [param position]: the
## root when no other does.
func soi_body_at(position: Vector3, t: float) -> StringName:
	if not valid:
		return &""
	if t == _soi_time and position == _soi_position:
		return _soi_body
	var current := _root
	while true:
		var inside: CelestialBody = null
		var nearest := INF
		for child: CelestialBody in _children.get(current.id, []):
			var distance := position.distance_to(position_of(child.id, t))
			if distance < soi_radius_of(child.id) and distance < nearest:
				inside = child
				nearest = distance
		if inside == null:
			break
		current = inside
	_soi_position = position
	_soi_time = t
	_soi_body = current.id
	return _soi_body


## The body whose velocity "stopped" means at [param position]: a body
## orbiting the SOI body (a station or gate) whose reference frame holds the
## point, else the SOI body itself. Frames nest: a body riding one that has a
## frame (a gate beside a station) may have its own, and of all the frames
## holding the point the nearest body's wins (so beside the station it is the
## station's, though the gate's frame reaches past it). A riding body's frame
## counts where it reaches past its parent's too (the stations by Sol's gate).
func reference_body_at(position: Vector3, t: float) -> StringName:
	var soi := soi_body_at(position, t)
	if soi == &"":
		return soi
	var found := soi
	var nearest := INF
	var open: Array = _children.get(soi, []).duplicate()
	while not open.is_empty():
		var child: CelestialBody = open.pop_back()
		if child.reference_radius_km <= 0.0:
			continue
		open.append_array(_children.get(child.id, []))  # Their frames may reach past this one's.
		var distance := position.distance_to(position_of(child.id, t))
		if distance < child.reference_radius_km * 1000.0 and distance < nearest:
			found = child.id
			nearest = distance
	return found


## The velocity "stopped" means at [param position]: see [method reference_body_at].
func reference_velocity_at(position: Vector3, t: float) -> Vector3:
	if not valid:
		return Vector3.ZERO
	return velocity_of(reference_body_at(position, t), t)


## Gravity on a ship at [param position], in m/s²: its SOI body's pull plus
## that body's acceleration on its rails, so a ship at rest beside the body
## keeps up with it. Inside a body that doesn't pull ships, only the
## rails acceleration (zero for a fixed star).
func gravity_at(position: Vector3, t: float) -> Vector3:
	if not valid:
		return Vector3.ZERO
	var id := soi_body_at(position, t)
	var body := _by_id[id]
	if not body.pulls_ships:
		return acceleration_of(id, t)
	var offset := position - position_of(id, t)
	var r := offset.length()
	var pull := Vector3.ZERO
	if r > 0.0:
		pull = -offset / (r * r * r) * body.gm()
	return pull + acceleration_of(id, t)


func _use_time(t: float) -> void:
	if t == _time:
		return
	# Swap in the other slot: kept if it holds t, else cleared for t.
	var kept_time := _other_time
	var kept_states := _other_states
	var kept_accelerations := _other_accelerations
	_other_time = _time
	_other_states = _states
	_other_accelerations = _accelerations
	_states = kept_states
	_accelerations = kept_accelerations
	_time = t
	if kept_time != t:
		_states.clear()
		_accelerations.clear()


func _compute_soi_radius(body: CelestialBody) -> float:
	if body.parent_id == &"":
		return INF
	if body.gm() <= 0.0 or body.orbit == null:
		return 0.0
	return Kepler.soi_radius(body.orbit.semi_major_axis_m(), body.gm(), _by_id[body.parent_id].gm())


func _state(id: StringName, t: float) -> Kepler.State:
	if not valid:
		return Kepler.State.new()
	_use_time(t)
	if _states.has(id):
		return _states[id]
	var body := _by_id[id]
	var s := Kepler.State.new()
	if body.parent_id != &"" and body.orbit == null:  # Rides its parent at an offset.
		var base := _state(body.parent_id, t)
		s.position = base.position + body.offset
		s.velocity = base.velocity
	elif body.parent_id != &"":
		var parent := _by_id[body.parent_id]
		var local := Kepler.state_at(body.orbit, parent.gm(), t * body.time_scale)
		var base := _state(body.parent_id, t)
		s.position = base.position + local.position
		s.velocity = base.velocity + local.velocity * body.time_scale
	_states[id] = s
	return s
