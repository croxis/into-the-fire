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


func _ringed() -> BodyLook:
	var look := BodyLook.new()
	look.ring_inner = 1.3
	look.ring_outer = 2.4
	look.seed = 4
	return look


func test_no_rings_unless_outer_is_beyond_inner() -> void:
	assert_false(BodyLook.new().has_rings())
	assert_true(_ringed().has_rings())
	var visual := BodyLook.new().make_visual()
	autofree(visual)
	assert_eq(visual.get_child_count(), 0, "a plain planet has no ring node")


func test_a_ringed_look_adds_a_flat_ring_reaching_the_outer_edge() -> void:
	var visual := _ringed().make_visual()
	autofree(visual)
	var rings := visual.get_node("Rings") as MeshInstance3D
	assert_not_null(rings)
	# The planet is a 0.5-radius sphere: a quad ring_outer across reaches 2.4 radii.
	assert_eq((rings.mesh as PlaneMesh).size, Vector2.ONE * 2.4)
	var material := rings.mesh.material as ShaderMaterial
	assert_eq(material.get_shader_parameter("inner_ratio"), 1.3)
	assert_eq(material.get_shader_parameter("outer_ratio"), 2.4)
	var planet := visual.mesh.material as ShaderMaterial
	assert_eq(planet.get_shader_parameter("ring_outer"), 2.4, "the planet knows its rings, to be shaded")
	# The rings do not change the radius SystemSky scales the body by.
	assert_almost_eq(SystemSky.scene_radius(visual), 0.5, 0.005)


func test_ring_profile_fades_at_the_edges_and_is_thick_between() -> void:
	var image := _ringed().ring_profile().get_image()
	assert_almost_eq(image.get_pixel(0, 0).a, 0.0, 0.01, "inner edge")
	assert_almost_eq(image.get_pixel(image.get_width() - 1, 0).a, 0.0, 0.01, "outer edge")
	var most := 0.0
	for x in image.get_width():
		most = maxf(most, image.get_pixel(x, 0).a)
	assert_gt(most, 0.3, "somewhere solid")
	assert_lt(most, 1.0001)


func test_ring_profile_follows_the_seed() -> void:
	var a := _ringed()
	var b := _ringed()
	var c := _ringed()
	c.seed = 99
	assert_eq(a.ring_profile().get_image().get_data(), b.ring_profile().get_image().get_data())
	assert_ne(a.ring_profile().get_image().get_data(), c.ring_profile().get_image().get_data())


func test_axial_tilt_turns_the_body_and_its_rings_together() -> void:
	var look := _ringed()
	look.axial_tilt_degrees = 30.0
	var visual := look.make_visual()
	add_child_autofree(visual)
	assert_almost_eq(visual.rotation.z, deg_to_rad(30.0), 1e-6)
	assert_almost_eq(visual.get_node("Rings").global_transform.basis.y.angle_to(Vector3.UP),
			deg_to_rad(30.0), 1e-5, "the ring's up leans with the body's")


func test_a_map_centred_elsewhere_is_turned_so_longitude_0_faces_minus_z() -> void:
	var look := BodyLook.new()
	look.albedo_map = PlaceholderTexture2D.new()
	look.axial_tilt_degrees = 30.0
	var upright: Node3D = autofree(look.make_visual())
	look.map_center_longitude_deg = 90.0
	var turned: Node3D = autofree(look.make_visual())
	# Centred on 90 E, longitude 0 is a quarter turn west of the middle: the +X side.
	assert_almost_eq(turned.basis * Vector3.RIGHT, upright.basis * Vector3.FORWARD, Vector3.ONE * 1e-6)
	assert_almost_eq(turned.basis.y, upright.basis.y, Vector3.ONE * 1e-6, "the axis stays where the tilt put it")


func test_ios_map_is_centred_on_180() -> void:
	# USGS-style mosaic: Pele's ring (255 W) is 0.29 of the way across.
	var look: BodyLook = load("res://systems/sol/io_look.tres")
	assert_eq(look.map_center_longitude_deg, 180.0)
