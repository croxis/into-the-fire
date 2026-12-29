class_name BodySurfaces
extends Node3D
## Makes a system's planets, moons and stars solid: a sphere of each body's
## radius_km in the zone's physics, on every peer, as its own place comes from
## the tick (System.ephemeris). Only bodies with mass: stations and gates are
## bodies too (mass 0), and ships hit their own hulls.
##
## A body that orbits is kinematic and moved each tick, as OrbitRails moves a
## station's hull: Jolt carries it over the step, so a ship touching a moon
## doing kilometres a second is pushed by it, not left deep inside it.

## The physics layer surfaces are on. They scan nothing, and only ship bodies
## scan them (SpaceObject), so no bay's Area3D or shape query ever finds one: a
## ship is made at the zone's origin, inside the star, before it is placed.
const LAYER := 1 << 22
## Further than this in one placement is a jump of the clock (a client's first
## sync), not an orbit: the body is teleported, as sweeping it there would hit
## everything on the way. The fastest moon moves about 1 km in a long step.
const TELEPORT_BEYOND := 10_000.0

var _ephemeris: Ephemeris
var _surfaces: Dictionary[StringName, StaticBody3D] = {}
var _moving: Dictionary[StringName, Vector3] = {}  # Where each was last put.


func _init(ephemeris: Ephemeris) -> void:
	name = "BodySurfaces"
	_ephemeris = ephemeris


func _enter_tree() -> void:
	NetworkTime.on_tick.connect(_on_tick)


func _exit_tree() -> void:
	NetworkTime.on_tick.disconnect(_on_tick)


func _ready() -> void:
	var now := System.seconds_at(NetworkTime.tick)
	for body in _ephemeris.system.bodies:
		if body.mass <= 0.0 or body.radius_km <= 0.0:
			continue
		var sphere := SphereShape3D.new()
		sphere.radius = body.radius_km * 1000.0
		var shape := CollisionShape3D.new()
		shape.shape = sphere
		var surface := StaticBody3D.new()
		surface.name = String(body.id)
		surface.collision_layer = LAYER
		surface.collision_mask = 0
		surface.position = _ephemeris.position_of(body.id, now)
		surface.add_child(shape)
		add_child(surface)
		_surfaces[body.id] = surface
		# An hour apart is far enough to tell an orbit from a held body.
		if _ephemeris.position_of(body.id, 0.0) != _ephemeris.position_of(body.id, 3600.0):
			PhysicsServer3D.body_set_mode(surface.get_rid(), PhysicsServer3D.BODY_MODE_KINEMATIC)
			_moving[body.id] = surface.position


## The solid sphere of [param body], or null if it has none. Its node stays where it
## was made (moves go straight to the physics server): take places from the ephemeris.
func surface_of(body: StringName) -> StaticBody3D:
	return _surfaces.get(body)


func _on_tick(_dt: float, tick: int) -> void:
	if _moving.is_empty():
		return
	var ticks := System.steps_at(self, tick)
	if ticks == 0:
		return
	# Where rails put things: the pilot's client flies its ship ahead of its tick.
	var galaxy := Galaxy.find_for(self)
	var here := float(tick)
	if galaxy and not multiplayer.is_server():
		here = galaxy.prediction_clock.tick_for(tick)
	var seconds := System.seconds_at(here + ticks)  # The start of the next tick.
	for id in _moving:
		_place(id, _ephemeris.position_of(id, seconds))


func _place(id: StringName, to: Vector3) -> void:
	var rid := _surfaces[id].get_rid()
	var jumped := to.distance_to(_moving[id]) > TELEPORT_BEYOND
	if jumped:
		PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis.IDENTITY, to))
	if jumped:
		PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_KINEMATIC)
	_moving[id] = to
