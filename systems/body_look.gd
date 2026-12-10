class_name BodyLook
extends Resource
## A planet's or moon's look as data, for SystemSky.body_looks: a texture
## lit by the sun, with an atmosphere rim and optional night lights, drawn by
## planet_body.gdshader. Bodies that need their own scene (the star,
## unshaded) stay in SystemSky.body_scenes.
##
## Later: a procedural look (a seed, baked to a cubemap) fills albedo_map the
## same way, so textured and procedural bodies share one shader.

## The surface, equirectangular (longitude across, latitude down; -Z is
## longitude 0). Turn the body's node to tilt or spin it.
@export var albedo_map: Texture2D
@export var tint := Color.WHITE
@export_group("Atmosphere")
@export var atmosphere_color := Color(0.45, 0.65, 1.0)
## 0 is airless (a moon).
@export_range(0.0, 4.0) var atmosphere_strength := 1.0
@export_range(0.5, 8.0) var atmosphere_power := 3.0
@export_group("Night lights")
## Lights on the dark side (cities); none if empty.
@export var night_map: Texture2D
@export_range(0.0, 8.0) var night_energy := 1.0


## A new sphere to draw this body: a 0.5-radius SphereMesh (SystemSky scales
## a body's scene to its radius_km) with the planet material.
func make_visual() -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 64
	mesh.rings = 32
	mesh.material = make_material()
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	return visual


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
