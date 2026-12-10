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
