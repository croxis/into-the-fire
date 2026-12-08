#@tool
extends MeshInstance3D
## Babylon 5's rotating section. Its angle is worked out from server time, not
## added up frame by frame, so every machine shows the same angle for the same
## moment: the server by its tick, a client at the tick it draws the station
## at (SnapshotClock, about 100 ms in the past). Added up on each machine and
## synced once a second, the angles drifted apart and snapped, and a ship held
## by a launch arm was shown off its arm.
##
## It turns about its local Z, the station's long axis: like every ship, Babylon 5
## points its nose (the cobra bays) along -Z.

##
## Its hull (the bodies of Main_Cylinder and Neck_Section) turns on ticks, not
## with the drawing: kinematic, placed each tick at the tick's angle on the
## station's place (its rails' when it rides them), so Jolt turns it over the
## step and a touching ship is carried along. Turned every frame as static
## bodies, they teleported (0.8 m a tick at the cylinder's skin). OrbitRails
## leaves these bodies to it (OrbitRails.PLACES_ITS_HULL).

## Farther than this from where Jolt has it, a hull body is moved at once
## (first placed, or its station put somewhere new), not swept there.
const TELEPORT_DISTANCE := 1000.0

@export var rpm = 0.75
## Turn by frame time instead of server time. Only for scenery outside a game,
## such as the title screen, where nothing is hosted and the tick never moves.
@export var free_running := false
var _start_angle := 0.0
var _hull: Array[PhysicsBody3D] = []
var _on_section: Array[Transform3D] = []  # Each hull body's place on the section.


func _init() -> void:
	add_to_group(OrbitRails.PLACES_ITS_HULL)


func _enter_tree() -> void:
	if not free_running and not NetworkTime.on_tick.is_connected(_on_tick):
		NetworkTime.on_tick.connect(_on_tick)


func _exit_tree() -> void:
	if NetworkTime.on_tick.is_connected(_on_tick):
		NetworkTime.on_tick.disconnect(_on_tick)


func _ready():
	name = 'rotation'
	_start_angle = rotation.z
	if free_running:
		return
	for body in find_children("*", "PhysicsBody3D", true, false):
		_hull.append(body)
		_on_section.append(global_transform.affine_inverse() * body.global_transform)


## The section's angle about z at [param server_ticks] (fractional), starting
## from [param start] at tick 0 and turning at [param turns_per_minute].
static func angle_at(start: float, turns_per_minute: float, server_ticks: float, tick_seconds: float) -> float:
	var turned := turns_per_minute * TAU / 60.0 * server_ticks * tick_seconds
	return fposmod(start + turned, TAU)


func _process(delta):
	if free_running:
		rotation.z = fposmod(rotation.z + rpm * TAU / 60.0 * delta, TAU)
		return
	rotation.z = angle_at(_start_angle, rpm, Galaxy.shown_tick(self), NetworkTime.ticktime)


## Places its hull where it is after this machine's [param tick]: on the
## station's place then (its rails' on a client, as OrbitRails), turned to the
## angle at the start of the next tick.
func _on_tick(_dt: float, tick: int) -> void:
	var station := _station()
	if station == null or _hull.is_empty():
		return
	var rails := station.get_component(OrbitRails) as OrbitRails
	var at := rails.tick_here(tick) if rails else float(tick)
	var station_to := rails.transform_after(at) if rails and rails.is_active() else station.global_transform
	var on_station: Transform3D = station.global_transform.affine_inverse() * (get_parent() as Node3D).global_transform
	var turned := transform
	turned.basis = Basis.from_euler(Vector3(rotation.x, rotation.y, angle_at(_start_angle, rpm, at + 1, NetworkTime.ticktime))) \
			* Basis.from_scale(scale)
	var section_to: Transform3D = station_to * on_station * turned
	for i in _hull.size():
		_place(_hull[i].get_rid(), section_to * _on_section[i])


## Moves a hull body to [param to] over the next step (kinematic), or at once
## when it is far off (a static body is moved without sweeping).
static func _place(rid: RID, to: Transform3D) -> void:
	var now: Transform3D = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM)
	var far := now.origin.distance_to(to.origin) > TELEPORT_DISTANCE
	if far or PhysicsServer3D.body_get_mode(rid) != PhysicsServer3D.BODY_MODE_KINEMATIC:
		PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, to)
		PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_KINEMATIC)
	else:
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, to)


func _station() -> SpaceObject:
	var node := get_parent()
	while node and not node is SpaceObject:
		node = node.get_parent()
	return node as SpaceObject
