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
	_ephemeris_cache = null


func _ready() -> void:
	# Its system must be ready (its ephemeris built): ScenarioLoader adds objects
	# to systems already in the tree.
	if body_id != &"":
		_start()


## True while it rides a body.
func is_active() -> bool:
	return _active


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
	var ephemeris := _ephemeris()
	return ephemeris.velocity_of(body_id, System.seconds_at(tick)) if ephemeris else Vector3.ZERO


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


func _on_tick(_dt: float, tick: int) -> void:
	if _active:
		object.place(transform_after(tick_here(tick)))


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
	object.place(transform_after(tick_here(NetworkTime.tick) - 1))
	object.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	object.freeze = true
	object.linear_velocity = Vector3.ZERO
	object.angular_velocity = Vector3.ZERO
	_active = true


func _ephemeris() -> Ephemeris:
	if _ephemeris_cache:
		return _ephemeris_cache
	var system := System.find_for(self)
	return system.ephemeris if system else null
