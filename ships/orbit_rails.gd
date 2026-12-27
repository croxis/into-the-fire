class_name OrbitRails
extends SpaceObjectComponent
## Puts its object on a body's Kepler rails: a station or jump gate that moves
## with a body of its system's Ephemeris (System.ephemeris; star systems step 2).
##
## Every machine works out the place from the tick, as Babylon 5's rotation
## already is, so a railed object needs no snapshots: the server and each client
## set it every tick from the same clock. Clients set it at their own present
## tick, where they fly their own ship, so docking and collisions line up.
##
## The object is kinematic: Jolt moves it to each tick's place over the step
## and other bodies hit it as a moving body. It keeps the turn it was placed
## with (owner, 2026-12-06: fixed in space).
##
## So is its hull: the bodies below it that hold its collision shapes (Babylon 5's
## are StaticBody3Ds in its sections, none on its own body). A static body has no
## velocity in Jolt and Godot sends a child's new place only at the next physics
## frame, after our step: B5's hull jumped 37.6 m a tick, a touching ship ended
## up deep inside it and was pushed out at hundreds of m/s, 1.35 km/s once
## (bug 2026-12-07). Made kinematic and placed with it each tick, Jolt moves them
## over the step (MoveKinematic), at the rails velocity.
##
## A part below the object that places its own hull bodies on ticks (Babylon 5's
## turning section) is in this group; rails leave its bodies to it.
const PLACES_ITS_HULL := &"places_its_hull"

## Free (no body) by default: a scenario names the body (ScenarioShip.rails_body).

## The body it rides, an id in its system's CelestialSystem; empty for free.
## Set before it enters a system (ScenarioLoader); clients get it in its state.
@export var body_id: StringName
## Where it rides from its body, in metres (world axes): a gate's vortex rides
## its gate's body this far off, at the gate's mouth (owner, 2026-12-07).
## Set with body_id; clients get it in its state.
@export var offset := Vector3.ZERO

var _active := false
var _basis := Basis.IDENTITY
var _ephemeris_cache: Ephemeris  # Its system's, found once when it starts.
var _hull: Array[PhysicsBody3D] = []  # Its hull bodies, kinematic while it rides.
# velocity_at's last question and answer: many ships ask a station's in one tick.
# By the exact (fractional) tick, so a client's eased clock offset counts.
var _velocity_tick := NAN
var _velocity_body: StringName
var _velocity := Vector3.ZERO
## Tests: the client clock to place it by, instead of its Galaxy's.
var prediction_clock_override: PredictionClock


func _enter_tree() -> void:
	super()
	if not NetworkTime.on_tick.is_connected(_on_tick):
		NetworkTime.on_tick.connect(_on_tick)
	if is_node_ready() and body_id != &"":  # Back in a system after leaving one.
		_start()


func _exit_tree() -> void:
	if NetworkTime.on_tick.is_connected(_on_tick):
		NetworkTime.on_tick.disconnect(_on_tick)
	_active = false  # Out of its system: no rails until it starts again.
	_velocity_tick = NAN
	_ephemeris_cache = null


func _ready() -> void:
	# Its system must be ready (its ephemeris built): ScenarioLoader adds objects
	# to systems already in the tree.
	if body_id != &"":
		_start()


## True while it rides a body.
func is_active() -> bool:
	return _active


## The turn it keeps as it rides. Not the node's, which physics rounds.
func turn() -> Quaternion:
	return (_basis if _active else object.global_basis).get_rotation_quaternion()


func get_state() -> Variant:
	if body_id == &"":
		return null
	return body_id if offset == Vector3.ZERO else [body_id, offset]


func apply_state(state: Variant) -> void:
	if state is Array and state.size() == 2:
		offset = state[1]
		state = state[0]
	if not state is StringName and not state is String:
		return
	body_id = StringName(state)
	if is_node_ready() and not _active:
		_start()


## Where it is after server tick [param tick]: its body at the start of the
## next tick, turned as it was placed.
func transform_after(tick: float) -> Transform3D:
	var ephemeris := _ephemeris()
	if ephemeris == null:
		return object.global_transform
	return Transform3D(_basis, ephemeris.position_of(body_id, System.seconds_at(tick + 1)) + offset)


## Its body's velocity at the start of server tick [param tick], in m/s.
func velocity_at(tick: float) -> Vector3:
	if tick == _velocity_tick and body_id == _velocity_body:
		return _velocity
	var ephemeris := _ephemeris()
	if ephemeris == null:
		return Vector3.ZERO
	var velocity_then := ephemeris.velocity_of(body_id, System.seconds_at(tick))
	if _active:  # Its system is settled (_ephemeris_cache).
		_velocity_tick = tick
		_velocity_body = body_id
		_velocity = velocity_then
	return velocity_then


## Its velocity now (this machine's tick, ahead as our own ship is on a client).
func velocity() -> Vector3:
	if not _active:
		return Vector3.ZERO
	var clock := _clock()
	return velocity_at(NetworkTime.tick + (clock.offset() if clock else 0.0))


## The velocity [param target] moves at on its rails at this machine's
## [param tick] (as it is placed there), or zero when it rides none.
static func velocity_of(target: SpaceObject, tick: int) -> Vector3:
	var rails := target.get_component(OrbitRails) as OrbitRails if target else null
	if rails == null or not rails.is_active():
		return Vector3.ZERO
	return rails.velocity_at(rails.tick_here(tick))


## The acceleration [param target] has on its rails at this machine's
## [param tick], in m/s² (their curve), or zero when it rides none.
static func acceleration_of(target: SpaceObject, tick: int) -> Vector3:
	var rails := target.get_component(OrbitRails) as OrbitRails if target else null
	if rails == null or not rails.is_active():
		return Vector3.ZERO
	var ephemeris := rails._ephemeris()
	return ephemeris.acceleration_of(rails.body_id, System.seconds_at(rails.tick_here(tick))) if ephemeris \
			else Vector3.ZERO


func _on_tick(_dt: float, tick: int) -> void:
	var ticks := System.steps_at(self, tick) if _active else 0
	if ticks > 0:
		_place(transform_after(tick_here(tick) + ticks - 1))


## Places it and its hull at [param to] in Jolt now. Each hull body keeps its
## place on the object as its node has it (B5's turning section turns there).
func _place(to: Transform3D) -> void:
	var from_object := object.global_transform.affine_inverse()
	for body in _hull:
		var on_object := from_object * body.global_transform
		PhysicsServer3D.body_set_state(body.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, to * on_object)
	object.place(to)


## The bodies below [param of] that are part of it and that rails place: not
## other space objects or anything they hold (a ship in a bay), nor Area3Ds,
## nor those of a part that places its own (PLACES_ITS_HULL).
static func hull_of(of: SpaceObject) -> Array[PhysicsBody3D]:
	var hull: Array[PhysicsBody3D] = []
	for node in of.find_children("*", "PhysicsBody3D", true, false):
		var above := node.get_parent()
		var own_placer := false
		while above and not above is SpaceObject:
			own_placer = own_placer or above.is_in_group(PLACES_ITS_HULL)
			above = above.get_parent()
		if above == of and not node is SpaceObject and not own_placer:
			hull.append(node)
	return hull


## The server tick to place it at when this machine runs [param tick]: the same
## on the server; on a client, where its own predicted ship is (PredictionClock),
## so the two agree (about 7 ticks ahead after a launch, 37.6 m a tick at B5).
## What it carries asks too (a launch arm holding a ship).
func tick_here(tick: int) -> float:
	var clock := _clock()
	return clock.tick_for(tick) if clock else float(tick)


func _clock() -> PredictionClock:
	if prediction_clock_override:
		return prediction_clock_override
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return null
	return object.galaxy.prediction_clock if object and object.galaxy else null


## Moves it onto its body at once (a teleport, before it turns kinematic: moved
## kinematically, Jolt would sweep it from the origin), then rides.
func _start() -> void:
	var ephemeris := _ephemeris()
	if ephemeris == null:
		push_error("OrbitRails on %s: its system has no bodies (celestial_system_id)" % object.name)
		return
	if not ephemeris.valid or ephemeris.system.find(body_id) == null:
		push_error("OrbitRails on %s: no body %s in its system" % [object.name, body_id])
		return
	_ephemeris_cache = ephemeris
	_basis = object.global_basis.orthonormalized()
	_hull = hull_of(object)
	var system := System.find_for(self)
	var ahead := system.ticks_ahead() if system else 0  # Beside what is there already.
	_place(transform_after(tick_here(NetworkTime.tick) + ahead - 1))
	object.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	object.freeze = true
	for body in _hull:  # Static or not, Godot never sets a body's mode again.
		PhysicsServer3D.body_set_mode(body.get_rid(), PhysicsServer3D.BODY_MODE_KINEMATIC)
	object.linear_velocity = Vector3.ZERO
	object.angular_velocity = Vector3.ZERO
	_active = true


func _ephemeris() -> Ephemeris:
	if _ephemeris_cache:
		return _ephemeris_cache
	var system := System.find_for(self)
	return system.ephemeris if system else null
