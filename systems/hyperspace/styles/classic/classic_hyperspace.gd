class_name ClassicHyperspace
extends HyperspaceStyle
## Classic Babylon 5 hyperspace's flashes (owner's reference video,
## 2026-12-05): each one lights the clouds, the fog and every ship at once,
## pale pink, from one far direction, so the light is a DirectionalLight3D
## (no shadows: about the cheapest light there is). HyperspaceFlashes decides
## when; this draws it. Dark spells dim the clouds and the ambient light.

## The player's "reduce flashes" setting (PlayerConfig).
const SETTING_SECTION := "graphics"
const SETTING_KEY := "reduce_flashes"

@export var world_environment: NodePath = ^"WorldEnvironment"
## The flash's light; its energy at a strong flash's peak is [member light_peak].
@export var light: NodePath = ^"FlashLight"
@export var light_peak := 2.5

var flashes := HyperspaceFlashes.new()

var _sky: ShaderMaterial
var _env: Environment
var _light: DirectionalLight3D
var _ambient := 1.0
var _fog_light := 1.0


func _ready() -> void:
	flashes.reduced = bool(PlayerConfig.get_config(SETTING_SECTION, SETTING_KEY, false))
	var we := get_node_or_null(world_environment) as WorldEnvironment
	if we and we.environment:
		# Its own copy: the scene's is shared by every instance.
		_env = we.environment.duplicate(true)
		we.environment = _env
		_ambient = _env.ambient_light_energy
		_fog_light = _env.fog_light_energy
		_sky = _env.sky.sky_material as ShaderMaterial if _env.sky else null
	_light = get_node_or_null(light) as DirectionalLight3D
	show_flash(0.0, 1.0, Vector3.UP)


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
	if _light:
		_light.light_energy = flash * light_peak
		_light.visible = flash > 0.01
		if _light.visible:
			_light.look_at(_light.global_position - from, Vector3.UP if absf(from.y) < 0.99 else Vector3.RIGHT)
