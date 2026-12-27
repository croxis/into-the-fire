class_name Turret
extends Node3D
## A two-axis turret (owner, 2026-11-29: a tick-driven angle gimbal): Body
## turns around the turret's up axis (traverse), Head raises around Body's side
## axis (elevation). Both are angles kept here and advanced on game ticks at
## capped rates, so the server and a gunner's client turn it alike, and two
## numbers say where it points (to send or replay later). Its guns are under
## Head and fire along their +Z, the way the turret faces at zero angles.
##
## Driven by a TurretCapability: toward a point (aim_at: an NPC gunner, at the
## lead point) or at rates (turn: a player gunner's controls). It never turns
## on its own.
##
## The approach (projected angles in the turret's own frame, so it works
## mounted anywhere on a hull) follows Neal Holtschulte's original script, after
## IndieQuest's ModularTurret.

## Traverse and elevation rates, degrees a second.
@export var traverse_speed_deg := 30.0
@export var elevation_speed_deg := 30.0
## Elevation limits, degrees above (+) the turret's base plane.
@export var min_elevation_deg := 0.0
@export var max_elevation_deg := 60.0

@export var camera: Camera3D

## Where it points now, radians: traverse around its up axis (0 = facing its
## +Z), elevation above its base plane.
var traverse := 0.0
var elevation := 0.0

@onready var body: Node3D = $Body
@onready var head: Node3D = $Body/Head


## Turns toward [param point] (world space) for [param dt] seconds, no faster
## than its rates and within its elevation limits.
func aim_at(point: Vector3, dt: float) -> void:
	var want := angles_to(point)
	var step_t := deg_to_rad(traverse_speed_deg) * dt
	var step_e := deg_to_rad(elevation_speed_deg) * dt
	traverse = wrapf(traverse + clampf(wrapf(want.x - traverse, -PI, PI), -step_t, step_t), -PI, PI)
	elevation += clampf(want.y - elevation, -step_e, step_e)
	_apply()


## Turns at [param rates] (x: traverse, y: elevation, each -1..1 of its full
## rate) for [param dt] seconds: a gunner's controls.
func turn(rates: Vector2, dt: float) -> void:
	traverse = wrapf(traverse + clampf(rates.x, -1, 1) * deg_to_rad(traverse_speed_deg) * dt, -PI, PI)
	elevation += clampf(rates.y, -1, 1) * deg_to_rad(elevation_speed_deg) * dt
	_apply()


## [traverse, elevation] (radians) that would point its guns at [param point],
## the elevation clamped to its limits. Along the line from its guns, not its
## pivot: they sit well off it (a Hyperion turret's 13 m up and 31 m out), and
## from the pivot its bolts passed that far wide. They move as it turns, so
## turning each tick toward this settles on the line.
func angles_to(point: Vector3) -> Vector2:
	var local := global_basis.inverse() * (point - gun_axis_origin())
	var t := atan2(local.x, local.z)
	var e := atan2(local.y, Vector2(local.x, local.z).length())
	return Vector2(t, clampf(e, deg_to_rad(min_elevation_deg), deg_to_rad(max_elevation_deg)))


## Whether [param point] is inside its elevation limits (it can traverse all
## the way round).
func can_reach(point: Vector3) -> bool:
	var local := global_transform.affine_inverse() * point
	var e := atan2(local.y, Vector2(local.x, local.z).length())
	return e >= deg_to_rad(min_elevation_deg) - 0.01 and e <= deg_to_rad(max_elevation_deg) + 0.01


## The way its guns fire now (unit, world space): Head's +Z.
func gun_axis() -> Vector3:
	return head.global_basis.z.normalized()


## Where its bolts start, roughly (world space): the middle of its guns.
func gun_axis_origin() -> Vector3:
	var gs := guns()
	if gs.is_empty():
		return head.global_position
	var sum := Vector3.ZERO
	for g in gs:
		sum += g.global_position
	return sum / gs.size()


## Its guns (the Gun nodes under Head).
func guns() -> Array[Gun]:
	var out: Array[Gun] = []
	for g in head.find_children("*", "", true, false):
		if g is Gun:
			out.append(g)
	return out


## Fires every gun of its ready at [param tick] (each has its own cooldown),
## for [param by] (Shot.sign):
## the turret is its console's weapons system (WeaponsCapability.trigger).
func fire_at(tick: int, rewind := 0, client_tick := -1, by: Character = null) -> void:
	for g in guns():
		g.fire_at(tick, rewind, client_tick, by)


## Whether any of its guns still works (ConsoleCapability.is_available).
func is_operational() -> bool:
	for g in guns():
		if SystemHealth.efficiency_of(g) > 0.0:
			return true
	return false


## Client: set by its TurretCapability while a player on this machine is gunning it:
## it is predicted here, so snapshots leave it alone (Ship.guns.show_turret_angles).
var predicted_here := false


func gunned_here() -> bool:
	return predicted_here


## Sets Body and Head from its angles (a snapshot drawn on a client).
func show_angles() -> void:
	_apply()


## Sets Body and Head from the angles (elevation in its limits).
func _apply() -> void:
	elevation = clampf(elevation, deg_to_rad(min_elevation_deg), deg_to_rad(max_elevation_deg))
	body.rotation = Vector3(0.0, traverse, 0.0)
	head.rotation = Vector3(-elevation, 0.0, 0.0)  # Raising its +Z is a negative turn about X.
