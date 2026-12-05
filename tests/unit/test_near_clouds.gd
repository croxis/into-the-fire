extends GutTest
## Hyperspace's near cloud banks (classic style, HIGH preset): billboards in a
## cube that follows the camera, wrapped by the shader, so a huge zone costs
## nothing and a far-out camera costs the GPU no precision.


func test_wrap_offset_stays_inside_the_cube_anywhere() -> void:
	var size := 4000.0
	for at in [Vector3.ZERO, Vector3(-1, -1, -1), Vector3(2.0e6, -1.5e6, 3.3e6), Vector3(-9.9e7, 0, 1)]:
		var o := NearClouds.wrap_offset(at, Vector3.ZERO, size)
		for axis in 3:
			assert_between(o[axis], 0.0, size, "%s" % at)


func test_moving_the_camera_moves_the_clouds_past() -> void:
	# A camera moving 100 m along x moves the wrap by 100 m (mod the cube):
	# the clouds stay put in space, so they pass the pilot.
	var a := NearClouds.wrap_offset(Vector3(3.0e6, 0, 0), Vector3.ZERO, 4000.0)
	var b := NearClouds.wrap_offset(Vector3(3.0e6 + 100.0, 0, 0), Vector3.ZERO, 4000.0)
	assert_almost_eq(fposmod(b.x - a.x, 4000.0), 100.0, 0.001)


func test_drift_moves_them_the_other_way() -> void:
	# Drifting the medium +x is the camera moving -x relative to it.
	var still := NearClouds.wrap_offset(Vector3.ZERO, Vector3.ZERO, 4000.0)
	var drifted := NearClouds.wrap_offset(Vector3.ZERO, Vector3(50, 0, 0), 4000.0)
	assert_almost_eq(fposmod(still.x - drifted.x, 4000.0), 50.0, 0.001)


func test_classic_shows_them_at_high_only() -> void:
	var style := Content.instantiate(HyperspaceVisual.DEFAULT_STYLE) as ClassicHyperspace
	add_child_autofree(style)
	style.set_process(false)
	var near := style.get_node("NearClouds") as NearClouds
	assert_not_null(near)
	for q in [HyperspaceStyle.Quality.LOW, HyperspaceStyle.Quality.MEDIUM]:
		style.apply_settings(q, false)
		assert_false(near.visible, "not at %s" % q)
		assert_false(near.is_processing())
	style.apply_settings(HyperspaceStyle.Quality.HIGH, false)
	assert_true(near.visible)
	assert_true(near.is_processing())


func test_clouds_fill_the_cube_and_follow() -> void:
	var style := Content.instantiate(HyperspaceVisual.DEFAULT_STYLE) as ClassicHyperspace
	add_child_autofree(style)
	var near := style.get_node("NearClouds") as NearClouds
	assert_eq(near.multimesh.instance_count, near.count)
	assert_eq(near.clouds.size(), near.count)
	for c in near.clouds:
		assert_true(c.r >= 0 and c.r < near.box_size and c.g >= 0 and c.g < near.box_size
				and c.b >= 0 and c.b < near.box_size, "in the cube")
		assert_between(c.a, near.min_size, near.max_size)
	var far := Vector3(2.0e6, 1.0e6, -3.0e6)
	near.follow(far)
	assert_eq(near.global_position, far)
	assert_eq(near.material().get_shader_parameter(&"wrap_offset"), NearClouds.wrap_offset(far, near.drift, near.box_size))
	style.show_flash(0.8, 0.5, Vector3.UP)
	assert_almost_eq(near.material().get_shader_parameter(&"flash"), 0.8, 0.001)
	assert_almost_eq(near.material().get_shader_parameter(&"dim"), 0.5, 0.001)
