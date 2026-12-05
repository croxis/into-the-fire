class_name ClassicHyperspace
extends HyperspaceStyle
## Classic Babylon 5 hyperspace, and its flashes (owner's reference video,
## 2026-12-05): each one lights the clouds, the fog and every ship at once,
## pale pink, from one far direction, so the light is a DirectionalLight3D
## (no shadows: about the cheapest light there is). HyperspaceFlashes decides
## when; this draws it. Dark spells dim the clouds and the ambient light.
##
## Quality: LOW draws the clouds with fewer noise layers and flashes without the
## light (sky, ambient and fog only, so ships are not lit by them); MEDIUM adds
## the light; HIGH more cloud detail and NearClouds, cloud banks that pass by.

## Cloud noise layers on screen and in the radiance cubemap, by quality.
const OCTAVES := {Quality.LOW: [3, 2], Quality.MEDIUM: [5, 3], Quality.HIGH: [6, 3]}

@export var world_environment: NodePath = ^"WorldEnvironment"
## The flash's light; its energy at a strong flash's peak is [member light_peak].
@export var light: NodePath = ^"FlashLight"
@export var light_peak := 2.5
## Cloud banks near the camera, drawn at HIGH only.
@export var near_clouds: NodePath = ^"NearClouds"

var flashes := HyperspaceFlashes.new()

var _sky: ShaderMaterial
var _env: Environment
var _light: DirectionalLight3D
var _near: NearClouds
var _ambient := 1.0
var _light_allowed := true
var _fog_light := 1.0


func _ready() -> void:
	var we := get_node_or_null(world_environment) as WorldEnvironment
	if we and we.environment:
		# Its own copy: the scene's is shared by every instance.
		_env = we.environment.duplicate(true)
		we.environment = _env
		_ambient = _env.ambient_light_energy
		_fog_light = _env.fog_light_energy
		_sky = _env.sky.sky_material as ShaderMaterial if _env.sky else null
	_light = get_node_or_null(light) as DirectionalLight3D
	_near = get_node_or_null(near_clouds) as NearClouds
	show_flash(0.0, 1.0, Vector3.UP)


func apply_settings(quality: Quality, reduce_flashes: bool) -> void:
	flashes.reduced = reduce_flashes
	_light_allowed = quality != Quality.LOW
	if _near:
		_near.visible = quality == Quality.HIGH
		_near.set_process(_near.visible)
	if _sky:
		_sky.set_shader_parameter(&"octaves", OCTAVES[quality][0])
		_sky.set_shader_parameter(&"cubemap_octaves", OCTAVES[quality][1])
	show_flash(flashes.flash, flashes.dim, flashes.direction)


func _process(delta: float) -> void:
	flashes.advance(delta)
	show_flash(flashes.flash, flashes.dim, flashes.direction)


## Draws a flash of [param flash] (0..1) from [param from], with everything at
## [param dim] brightness. Tests call it directly.
func show_flash(flash: float, dim: float, from: Vector3) -> void:
	if _sky:
		_sky.set_shader_parameter(&"flash", flash)
		_sky.set_shader_parameter(&"dim", dim)
	if _env:
		_env.ambient_light_energy = _ambient * dim * (1.0 + flash * 2.0)
		_env.fog_light_energy = _fog_light * dim * (1.0 + flash * 3.0)
	if _near and _near.material():
		_near.material().set_shader_parameter(&"flash", flash)
		_near.material().set_shader_parameter(&"dim", dim)
	if _light:
		_light.light_energy = flash * light_peak
		_light.visible = _light_allowed and flash > 0.01
		if _light.visible:
			_light.look_at(_light.global_position - from, Vector3.UP if absf(from.y) < 0.99 else Vector3.RIGHT)
