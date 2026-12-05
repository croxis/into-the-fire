class_name NearClouds
extends MultiMeshInstance3D
## Cloud banks near the camera, so a pilot sees hyperspace move past (the sky
## is at infinity and never does). Hyperspace is thousands of km across, so
## the clouds don't fill it: [member count] billboards live in a cube of
## [member box_size] around the camera, and the shader wraps each one into
## that cube (a cloud left behind comes back ahead). The node follows the
## camera and hands the shader only the camera's place modulo the cube, so a
## camera thousands of km out costs the GPU no precision.
##
## Fog hides them by 3 km, and they fade out before the cube's edge, so the
## wrap is never seen. Cost: overdraw of soft translucent quads, worst inside
## a bank; that is why it is the HIGH preset only (HyperspaceStyle.Quality).
##
## [member drift] moves the clouds through space; currents will set it later.

## Clouds in the cube.
@export var count := 160
## The cube's edge (metres). Half of it should reach past the fog's end.
@export var box_size := 4000.0
## A cloud's size range (metres).
@export var min_size := 400.0
@export var max_size := 1200.0
## How the medium moves (m/s); later, currents.
@export var drift_velocity := Vector3(3.0, 0.5, -2.0)

## Where the medium has moved to (metres).
var drift := Vector3.ZERO
## Each cloud: xyz its place in the cube, w (a) its size; the MultiMesh's
## custom data (kept here too: a headless renderer keeps none).
var clouds := PackedColorArray()


func _ready() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(1, 1)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = count
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150  # Cosmetic: the same clouds every time.
	clouds.resize(count)
	for i in count:
		clouds[i] = Color(rng.randf() * box_size, rng.randf() * box_size,
				rng.randf() * box_size, rng.randf_range(min_size, max_size))
		mm.set_instance_transform(i, Transform3D.IDENTITY)
		# The shader wraps and billboards it.
		mm.set_instance_custom_data(i, clouds[i])
	multimesh = mm
	custom_aabb = AABB(Vector3.ONE * -box_size, Vector3.ONE * box_size * 2.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if material_override:
		# Its own copy: flashes change it every frame.
		material_override = material_override.duplicate()
		material().set_shader_parameter(&"box_size", box_size)


## Its ShaderMaterial, or null.
func material() -> ShaderMaterial:
	return material_override as ShaderMaterial


func _process(delta: float) -> void:
	drift += drift_velocity * delta
	var camera := viewing_camera()
	if camera:
		follow(camera.global_position)


## Follows a camera at [param at]: the node sits on it, the shader gets its
## place in the cube.
func follow(at: Vector3) -> void:
	global_position = at
	if material():
		material().set_shader_parameter(&"wrap_offset", wrap_offset(at, drift, box_size))


## [param camera] less [param moved], modulo the cube: small numbers, whatever
## the camera's distance from the origin (worked out in doubles here).
static func wrap_offset(camera: Vector3, moved: Vector3, size: float) -> Vector3:
	var p := camera - moved
	return Vector3(fposmod(p.x, size), fposmod(p.y, size), fposmod(p.z, size))


## The camera that draws this zone: the window's (ZoneView copies the zone
## camera into it), else this viewport's.
func viewing_camera() -> Camera3D:
	var root_camera := get_tree().root.get_camera_3d() if is_inside_tree() else null
	if root_camera and root_camera.get_world_3d() == get_world_3d():
		return root_camera
	return get_viewport().get_camera_3d() if is_inside_tree() else null

