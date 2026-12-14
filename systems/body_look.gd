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
@export_group("Rings")
## The ring's edges in planet radii (a planet's own is 1); no rings unless
## ring_outer is more than ring_inner.
@export var ring_inner := 0.0
@export var ring_outer := 0.0
@export var ring_color := Color(0.78, 0.7, 0.58)
## How solid the ring is (0 to 1).
@export_range(0.0, 1.0) var ring_density := 0.7
## A strip across the ring, inner edge to outer (colour and see-through
## alpha); made from the seed if empty.
@export var ring_texture: Texture2D
@export_group("Orientation")
## The tilt of the body's axis (and its rings) from the system's up, in
## degrees (a 90 degree tilt lies on its side).
@export_range(-180.0, 180.0) var axial_tilt_degrees := 0.0
## The longitude (degrees east) in the middle of albedo_map. Longitude 0 is drawn
## at -Z, the face a tidally locked body shows its parent. Many moon mosaics are
## centred on 180.
@export_range(-180.0, 180.0) var map_center_longitude_deg := 0.0
@export_group("Night lights")
## Lights on the dark side (cities); none if empty.
@export var night_map: Texture2D
@export_range(0.0, 8.0) var night_energy := 1.0


var _baked: Texture2D
var _baking := false
var _ring_profile: Texture2D


func has_rings() -> bool:
	return ring_outer > ring_inner and ring_outer > 0.0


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
	# Tilt the axis, then spin about it to bring the map's longitude 0 to -Z.
	visual.basis = Basis(Vector3.BACK, deg_to_rad(axial_tilt_degrees)) \
			* Basis(Vector3.UP, deg_to_rad(map_center_longitude_deg))
	if has_rings():
		visual.add_child(_make_rings())
	return visual


## The ring: a flat quad on the equator, cut to an annulus by the shader. The
## planet is a 0.5-radius sphere, so a quad ring_outer wide reaches ring_outer
## radii.
func _make_rings() -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * ring_outer
	var material := ShaderMaterial.new()
	material.shader = load("res://systems/planet_ring.gdshader")
	material.set_shader_parameter("ring_profile", ring_profile())
	material.set_shader_parameter("inner_ratio", ring_inner)
	material.set_shader_parameter("outer_ratio", ring_outer)
	plane.material = material
	var rings := MeshInstance3D.new()
	rings.name = "Rings"
	rings.mesh = plane
	return rings


## The ring's strip: ring_texture, or made from the seed: bands of fine
## ripples, a few gaps, faded at both edges, ring_density thick.
func ring_profile() -> Texture2D:
	if ring_texture:
		return ring_texture
	if _ring_profile:
		return _ring_profile
	const WIDTH := 1024
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 0.03
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed) + 1
	var gaps: Array[Vector2] = []  # Centre (0..1) and half-width.
	for i in 3:
		gaps.append(Vector2(rng.randf_range(0.15, 0.9), rng.randf_range(0.01, 0.04)))
	var image := Image.create(WIDTH, 1, false, Image.FORMAT_RGBA8)
	for x in WIDTH:
		var u := float(x) / (WIDTH - 1)
		var ripples := 0.5 + 0.5 * noise.get_noise_1d(x)
		var alpha := ring_density * lerpf(0.35, 1.0, ripples)
		for gap in gaps:
			var d := (u - gap.x) / gap.y
			alpha *= 1.0 - 0.95 * exp(-d * d)
		alpha *= smoothstep(0.0, 0.04, u) * smoothstep(1.0, 0.96, u)
		var shade := lerpf(0.8, 1.15, ripples)
		var color := Color(ring_color.r * shade, ring_color.g * shade, ring_color.b * shade, clampf(alpha, 0.0, 1.0))
		image.set_pixel(x, 0, color)
	image.generate_mipmaps()
	_ring_profile = ImageTexture.create_from_image(image)
	return _ring_profile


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
	if has_rings():
		material.set_shader_parameter("ring_profile", ring_profile())
		material.set_shader_parameter("ring_inner", ring_inner)
		material.set_shader_parameter("ring_outer", ring_outer)
	return material
