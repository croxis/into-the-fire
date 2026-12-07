class_name SpaceBackdrop
extends Node3D
## Client: the space behind everything (owner 2026-12-06): its background
## nebulae, what metal reflects, and the nebulae's fill light. SystemSky (a
## star system's sun and bodies) is one; the title screen and test_system use
## it as it is. Nothing on headless machines.
##
## - Nebulae (Nebula resources, at most MAX_NEBULAE) are drawn by the sky
##   shader (space_sky.gdshader): first, at infinity. The star field adds its
##   stars over them (star.gdshader blends by adding), so stars and nebula mix
##   instead of one covering the other.
## - Metal reflects the nebulae and reflection_sky, a dim panorama that is
##   never drawn (the star field is the sky). Starfury hulls are fully
##   metallic: with nothing to reflect they stayed dark in full sun.
## - Otherwise no ambient light, so eclipses and shadows stay near black; but
##   see REFLECTION_AMBIENT.
## - The brightest nebula (its light_energy) is a fill light from where it is,
##   in its light_color. None: space is realistic near black.
## - Rotating this node turns its nebulae and their light, so one shared
##   Nebula can sit in view of each scene's cameras.

const MAX_NEBULAE := 4
## Ambient light (linear) kept when metal reflects anything. Godot's specular
## occlusion scales reflections by the ambient light's brightness
## (scene_forward_clustered.glsl): at 0 metal reflects nothing at all. For
## Starfury metal (roughness 0.55) 0.028 lets them through whole; fully
## metallic hulls take no diffuse ambient, and the rest gets 3%.
const REFLECTION_AMBIENT := 0.03
const SKY_SHADER := preload("res://systems/space_sky.gdshader")

## The background nebulae, drawn in this order (at most MAX_NEBULAE).
@export var nebulae: Array[Nebula] = []
## What metal reflects (an equirectangular panorama), or none. Never drawn.
@export var reflection_sky: Texture2D
@export var reflection_energy := 1.0
## Scales the fill light here: a scene may want a shared nebula's glow
## brighter (the title screen, close to Babylon 5).
@export_range(0.0, 10.0, 0.01) var fill_scale := 1.0

var environment: WorldEnvironment
## The brightest nebula's light, if any.
var fill: DirectionalLight3D


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	build()


## Makes the environment and fill light (_ready, on drawing machines).
func build() -> void:
	if nebulae.size() > MAX_NEBULAE:
		push_warning("%s: at most %d nebulae are drawn, not %d" % [name, MAX_NEBULAE, nebulae.size()])
	environment = WorldEnvironment.new()
	environment.name = "WorldEnvironment"
	environment.environment = space_environment(nebulae, reflection_sky, reflection_energy,
			(global_basis if is_inside_tree() else basis).orthonormalized())
	add_child(environment)
	var brightest := _brightest(nebulae)
	if brightest:
		fill = DirectionalLight3D.new()
		fill.name = "NebulaLight"
		fill.light_color = brightest.light_color
		fill.light_energy = brightest.light_energy * fill_scale
		fill.basis = _facing(-brightest.direction)  # Shines from the nebula.
		add_child(fill)


## Space: black, no ambient light, with [param drawn] nebulae on its sky
## (turned by [param turn]) and metal reflecting them and [param reflections]
## (at [param energy]), if any.
static func space_environment(drawn: Array[Nebula] = [], reflections: Texture2D = null,
		energy := 1.0, turn := Basis()) -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color.BLACK
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.BLACK
	e.ambient_light_energy = 0.0
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	var shown := drawn.filter(func(n: Nebula) -> bool: return n != null and n.texture != null)
	shown = shown.slice(0, MAX_NEBULAE)
	if shown.is_empty() and reflections == null:
		return e
	e.background_mode = Environment.BG_SKY
	e.sky = Sky.new()
	e.sky.sky_material = sky_material(shown, reflections, energy, turn)
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	var a := REFLECTION_AMBIENT
	e.ambient_light_color = Color(a, a, a).linear_to_srgb()
	e.ambient_light_energy = 1.0
	return e


## The sky shader's material for [param drawn] nebulae, turned by
## [param turn] (the backdrop's rotation), and [param reflections].
static func sky_material(drawn: Array, reflections: Texture2D, energy: float,
		turn := Basis()) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SKY_SHADER
	var textures: Array[Texture2D] = []
	var forward := PackedVector3Array()
	var up := PackedVector3Array()
	var right := PackedVector3Array()
	var size := PackedVector4Array()
	var color := PackedVector3Array()
	for i in MAX_NEBULAE:
		var n: Nebula = drawn[i] if i < drawn.size() else null
		var f := turn * n.frame() if n else Basis()
		textures.append(n.texture if n else null)
		forward.append(-f.z)
		up.append(f.y)
		right.append(f.x)
		size.append(Vector4(deg_to_rad(n.width_deg), deg_to_rad(n.height()), n.edge_fade,
				1.0 if n.width_deg >= 360.0 else 0.0) if n else Vector4.ONE)
		var c := n.tint * n.energy if n else Color.BLACK
		color.append(Vector3(c.r, c.g, c.b))
	m.set_shader_parameter("nebula_count", drawn.size())
	m.set_shader_parameter("nebula_texture", textures)
	m.set_shader_parameter("nebula_forward", forward)
	m.set_shader_parameter("nebula_up", up)
	m.set_shader_parameter("nebula_right", right)
	m.set_shader_parameter("nebula_size", size)
	m.set_shader_parameter("nebula_color", color)
	m.set_shader_parameter("reflection", reflections)
	m.set_shader_parameter("has_reflection", reflections != null)
	m.set_shader_parameter("reflection_energy", energy)
	return m


static func _brightest(from: Array[Nebula]) -> Nebula:
	var best: Nebula = null
	for n in from.slice(0, MAX_NEBULAE):
		if n and n.light_energy > 0.0 and (best == null or n.light_energy > best.light_energy):
			best = n
	return best


## A basis whose -Z (where a light shines) points along [param direction].
static func _facing(direction: Vector3) -> Basis:
	var d := direction.normalized()
	var up := Vector3.UP if absf(d.dot(Vector3.UP)) < 0.99 else Vector3.FORWARD
	return Basis.looking_at(d, up)
