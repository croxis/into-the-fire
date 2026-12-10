extends GutTest
## BodyLook: a planet's look as data (texture, atmosphere, night lights),
## which makes the mesh and planet_body.gdshader material SystemSky draws.


func _look() -> BodyLook:
	var look := BodyLook.new()
	look.albedo_map = PlaceholderTexture2D.new()
	look.atmosphere_strength = 2.0
	look.tint = Color(0.5, 0.6, 0.7)
	return look


func test_make_visual_is_a_sphere_mesh_with_the_planet_shader() -> void:
	var visual := _look().make_visual()
	autofree(visual)
	assert_true(visual.mesh is SphereMesh)
	var material := visual.mesh.material as ShaderMaterial
	assert_not_null(material)
	assert_eq(material.shader.resource_path, "res://systems/planet_body.gdshader")


func test_the_look_reaches_the_shader_parameters() -> void:
	var look := _look()
	var visual := look.make_visual()
	autofree(visual)
	var material := visual.mesh.material as ShaderMaterial
	assert_eq(material.get_shader_parameter("albedo_map"), look.albedo_map)
	assert_eq(material.get_shader_parameter("atmosphere_strength"), 2.0)
	assert_eq(material.get_shader_parameter("tint"), Color(0.5, 0.6, 0.7))


func test_no_night_map_leaves_the_shader_default() -> void:
	var visual := _look().make_visual()
	autofree(visual)
	assert_null((visual.mesh.material as ShaderMaterial).get_shader_parameter("night_map"))


func test_scene_radius_matches_the_mesh_so_sky_scales_it_true() -> void:
	var visual := _look().make_visual()
	autofree(visual)
	# A polygon sphere: its bounds fall a hair short of the true radius.
	assert_almost_eq(SystemSky.scene_radius(visual), 0.5, 0.005)


func test_a_seed_gives_the_same_planet_every_time_and_seeds_differ() -> void:
	var a := BodyLook.new()
	a.seed = 7
	var b := BodyLook.new()
	b.seed = 7
	var c := BodyLook.new()
	c.seed = 8
	assert_eq(a.seed_offset(), b.seed_offset())
	assert_ne(a.seed_offset(), c.seed_offset())


func test_generator_material_carries_the_look() -> void:
	var look := BodyLook.new()
	look.kind = BodyLook.Kind.GAS_GIANT
	look.bands = 14.0
	look.palette_mid = Color(0.9, 0.5, 0.2)
	var material := PlanetBaker.generator_material(look)
	assert_eq(material.get_shader_parameter("kind"), 2, "the shader's GAS_GIANT")
	assert_eq(material.get_shader_parameter("bands"), 14.0)
	assert_eq(material.get_shader_parameter("c_mid"), Color(0.9, 0.5, 0.2))
	assert_eq(material.get_shader_parameter("seed_offset"), look.seed_offset())


func test_a_procedural_visual_still_builds_where_nothing_is_drawn() -> void:
	var look := BodyLook.new()
	look.kind = BodyLook.Kind.ROCKY
	var visual := look.make_visual()
	autofree(visual)
	assert_not_null(visual.mesh)
	if not PlanetBaker.can_bake():
		assert_null((visual.mesh.material as ShaderMaterial).get_shader_parameter("albedo_map"))
