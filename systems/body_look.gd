class_name BodyLook
extends Resource
## A planet's or moon's look as data, for SystemSky.body_looks: a texture
## lit by the sun, with an atmosphere rim and optional night lights, drawn by
## planet_body.gdshader. Bodies that need their own scene (the star,
## unshaded) stay in SystemSky.body_scenes.
##
## A body with no texture can be procedural: set kind and a seed, and the
## client bakes the surface once (PlanetBaker) into the same kind of map, so
## textured and procedural bodies share planet_body.gdshader.

enum Kind { TEXTURE, ROCKY, GAS_GIANT }  # Matches ROCKY and GAS_GIANT in planet_gen.gdshader.

## The surface, equirectangular (longitude across, latitude down; -Z is
## longitude 0). Turn the body's node to tilt or spin it.
@export var albedo_map: Texture2D
@export var tint := Color.WHITE
@export_group("Procedural")
## TEXTURE draws albedo_map. The others make the map from the settings below,
## unless albedo_map is set.
@export var kind := Kind.TEXTURE
@export var seed := 1
## Width of the baked map in pixels (the height is half): 2048 is about 11 MB.
@export_range(512, 8192, 512) var map_width := 2048
## Rocky: ground colours low to high, and the ocean.
@export var palette_low := Color(0.35, 0.28, 0.2)
@export var palette_mid := Color(0.55, 0.45, 0.32)
@export var palette_high := Color(0.8, 0.72, 0.6)
@export var ocean_color := Color(0.05, 0.15, 0.35)
## Rocky: the share of the surface under ocean; 0 is dry.
@export_range(0.0, 1.0) var sea_level := 0.0
## Rocky: ice from this latitude up (0 equator, 1 pole); 1 is none.
@export_range(0.0, 1.0) var ice_line := 0.85
## Gas giant: bands from pole to pole (palette_low, mid, high colour them).
@export_range(2.0, 24.0) var bands := 9.0
@export_group("Atmosphere")
@export var atmosphere_color := Color(0.45, 0.65, 1.0)
## 0 is airless (a moon).
@export_range(0.0, 4.0) var atmosphere_strength := 1.0
@export_range(0.5, 8.0) var atmosphere_power := 3.0
@export_group("Night lights")
## Lights on the dark side (cities); none if empty.
@export var night_map: Texture2D
@export_range(0.0, 8.0) var night_energy := 1.0


var _baked: Texture2D
var _baking := false


## The seed as an offset into the noise, so each seed is a different planet.
func seed_offset() -> Vector3:
	var r := RandomNumberGenerator.new()
	r.seed = hash(seed)
	return Vector3(r.randf(), r.randf(), r.randf()) * 1000.0


## A new sphere to draw this body: a 0.5-radius SphereMesh (SystemSky scales
## a body's scene to its radius_km) with the planet material.
func make_visual() -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 64
	mesh.rings = 32
	mesh.material = make_material()
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	if kind != Kind.TEXTURE and albedo_map == null:
		_use_baked_map(visual, mesh.material)
	return visual


## Gives [param material] the baked map: now if it is made, else when the
## visual is in the tree and the bake is done (plain tint until then). Nothing
## on a machine that does not draw.
func _use_baked_map(visual: MeshInstance3D, material: ShaderMaterial) -> void:
	if _baked:
		material.set_shader_parameter("albedo_map", _baked)
	elif PlanetBaker.can_bake():
		# Deferred: the parent is still busy adding the visual.
		visual.tree_entered.connect(_bake_for.bind(visual, material), CONNECT_ONE_SHOT | CONNECT_DEFERRED)


func _bake_for(visual: MeshInstance3D, material: ShaderMaterial) -> void:
	if _baking:
		return
	_baking = true
	_baked = await PlanetBaker.bake(visual, self)
	_baking = false
	material.set_shader_parameter("albedo_map", _baked)


func make_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://systems/planet_body.gdshader")
	if albedo_map:
		material.set_shader_parameter("albedo_map", albedo_map)
	material.set_shader_parameter("tint", tint)
	material.set_shader_parameter("atmosphere_color", atmosphere_color)
	material.set_shader_parameter("atmosphere_strength", atmosphere_strength)
	material.set_shader_parameter("atmosphere_power", atmosphere_power)
	if night_map:
		material.set_shader_parameter("night_map", night_map)
	material.set_shader_parameter("night_energy", night_energy)
	return material
