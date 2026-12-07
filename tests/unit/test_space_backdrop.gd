extends GutTest
## Background nebulae (owner 2026-12-06): a Nebula resource (texture,
## direction, size in degrees) that any system or the title screen can list on
## its SpaceBackdrop; the sky shader draws them first, at infinity, and metal
## reflects them. The brightest gives the system its fill light. Stars add
## their light over them rather than covering them.

var backdrop: SpaceBackdrop


func before_each() -> void:
	backdrop = SpaceBackdrop.new()
	add_child_autofree(backdrop)


## A texture [param w] x [param h] pixels.
func _texture(w: int, h: int) -> Texture2D:
	return ImageTexture.create_from_image(Image.create(w, h, false, Image.FORMAT_RGBA8))


func _nebula(direction: Vector3, light_energy := 0.1) -> Nebula:
	var n := Nebula.new()
	n.texture = _texture(400, 100)
	n.direction = direction
	n.light_energy = light_energy
	return n


func test_its_height_follows_the_picture_unless_set() -> void:
	var n := _nebula(Vector3.FORWARD)
	n.width_deg = 80.0
	assert_almost_eq(n.height(), 20.0, 1e-9, "400 x 100 pixels: a quarter as tall")
	n.height_deg = 30.0
	assert_eq(n.height(), 30.0)


func test_its_centre_is_where_it_is_and_roll_turns_it() -> void:
	var n := _nebula(Vector3(1, 0, 0))
	var frame := n.frame()
	assert_almost_eq(-frame.z, Vector3(1, 0, 0), Vector3.ONE * 1e-9, "looking at it: its centre")
	assert_almost_eq(frame.y, Vector3.UP, Vector3.ONE * 1e-9, "upright by default")
	n.roll_deg = 90.0
	assert_almost_eq(n.frame().y.dot(Vector3.UP), 0.0, 1e-9, "rolled a quarter turn")
	assert_almost_eq(-n.frame().z, Vector3(1, 0, 0), Vector3.ONE * 1e-9, "still centred there")


func test_where_a_direction_falls_on_the_picture() -> void:
	var n := _nebula(Vector3.FORWARD)
	n.width_deg = 80.0  # 20 high.
	assert_almost_eq(n.uv_at(Vector3.FORWARD), Vector2(0.5, 0.5), Vector2.ONE * 1e-9, "centre")
	var left := Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(20.0))
	assert_almost_eq(n.uv_at(left), Vector2(0.25, 0.5), Vector2.ONE * 1e-9, "20 degrees left: a quarter in")
	var up := Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(5.0))
	assert_almost_eq(n.uv_at(up), Vector2(0.5, 0.25), Vector2.ONE * 1e-9, "5 degrees up: a quarter down")
	assert_false(n.covers(Vector3.BACK), "behind you: not on it")
	assert_false(n.covers(Vector3.FORWARD.rotated(Vector3.RIGHT, deg_to_rad(15.0))), "above its top")


func test_a_full_circle_wraps_round() -> void:
	var n := _nebula(Vector3.FORWARD)
	n.width_deg = 360.0
	assert_true(n.covers(Vector3.BACK), "a band all the way round")


func test_the_sky_shader_gets_each_nebula() -> void:
	var a := _nebula(Vector3(1, 0, 0))
	var b := _nebula(Vector3(0, 0, 1))
	b.roll_deg = 30.0
	backdrop.nebulae = [a, b]
	backdrop.build()
	var e := backdrop.environment.environment
	assert_eq(e.background_mode, Environment.BG_SKY, "drawn first, at infinity")
	var sky := e.sky.sky_material as ShaderMaterial
	assert_eq(sky.get_shader_parameter("nebula_count"), 2)
	assert_eq(sky.get_shader_parameter("nebula_texture")[1], b.texture)
	assert_almost_eq(sky.get_shader_parameter("nebula_up")[1], b.frame().y, Vector3.ONE * 1e-6)
	assert_almost_eq(sky.get_shader_parameter("nebula_forward")[0], -a.frame().z, Vector3.ONE * 1e-6)
	assert_eq(e.reflected_light_source, Environment.REFLECTION_SOURCE_SKY, "metal reflects them")


func test_at_most_four() -> void:
	backdrop.nebulae = [_nebula(Vector3.FORWARD), _nebula(Vector3.BACK), _nebula(Vector3.LEFT),
			_nebula(Vector3.RIGHT), _nebula(Vector3.UP)]
	backdrop.build()
	assert_push_warning("at most 4")
	var sky := backdrop.environment.environment.sky.sky_material as ShaderMaterial
	assert_eq(sky.get_shader_parameter("nebula_count"), SpaceBackdrop.MAX_NEBULAE)


func test_the_brightest_nebula_is_the_fill_light() -> void:
	var dim := _nebula(Vector3(0, 0, 1), 0.05)
	var bright := _nebula(Vector3(1, 0, 0), 0.2)
	bright.light_color = Color.RED
	backdrop.nebulae = [dim, bright]
	backdrop.build()
	assert_not_null(backdrop.fill)
	assert_eq(backdrop.fill.light_color, Color.RED)
	assert_eq(backdrop.fill.light_energy, 0.2)
	assert_almost_eq(-backdrop.fill.basis.z, Vector3(-1, 0, 0), Vector3.ONE * 1e-6, "shining from it")


func test_a_scene_can_brighten_a_shared_nebulas_light() -> void:
	# The title screen lit B5 at 0.31 with the same nebula a system lights at 0.1.
	backdrop.nebulae = [_nebula(Vector3(1, 0, 0), 0.1)]
	backdrop.fill_scale = 3.1
	backdrop.build()
	assert_almost_eq(backdrop.fill.light_energy, 0.31, 1e-6)


func test_turning_the_backdrop_turns_its_nebulae() -> void:
	# One nebula serves several scenes; each turns it into its cameras' view
	# by rotating its SpaceBackdrop (the title screen looks along +X).
	var n := _nebula(Vector3(0, 0, -1))
	backdrop.nebulae = [n]
	backdrop.rotation = Vector3(0, deg_to_rad(-90.0), 0)
	backdrop.build()
	var sky := backdrop.environment.environment.sky.sky_material as ShaderMaterial
	assert_almost_eq(sky.get_shader_parameter("nebula_forward")[0], Vector3(1, 0, 0), Vector3.ONE * 1e-6)
	assert_almost_eq(sky.get_shader_parameter("nebula_up")[0], Vector3.UP, Vector3.ONE * 1e-6)
	assert_almost_eq(-backdrop.fill.global_basis.z, Vector3(-1, 0, 0), Vector3.ONE * 1e-6,
			"its light turns with it")


func test_without_nebulae_space_is_black() -> void:
	backdrop.build()
	var e := backdrop.environment.environment
	assert_eq(e.background_mode, Environment.BG_COLOR)
	assert_eq(e.background_color, Color.BLACK)
	assert_eq(e.reflected_light_source, Environment.REFLECTION_SOURCE_DISABLED)
	assert_null(backdrop.fill)


func test_a_reflection_sky_alone_is_reflected_not_drawn() -> void:
	backdrop.reflection_sky = _texture(64, 32)
	backdrop.build()
	var e := backdrop.environment.environment
	assert_eq(e.background_mode, Environment.BG_SKY, "the sky shader draws the background")
	var sky := e.sky.sky_material as ShaderMaterial
	assert_eq(sky.get_shader_parameter("nebula_count"), 0, "so only black")
	assert_eq(sky.get_shader_parameter("reflection"), backdrop.reflection_sky)
	assert_eq(e.reflected_light_source, Environment.REFLECTION_SOURCE_SKY)


func test_stars_add_their_light_over_the_nebula() -> void:
	# Drawn over it with alpha blending, a star covered the nebula behind it,
	# or the nebula the star: added, they blend whichever draws first.
	var code := (load("res://addons/star_field/star.gdshader") as Shader).code
	assert_string_contains(code, "blend_add")
	assert_false(code.contains("blend_mix"))


func test_ran_and_test_system_share_the_epsilon_nebula() -> void:
	var nebula := load("res://systems/nebulae/epsilon_nebula.tres") as Nebula
	assert_not_null(nebula)
	for id in [&"b5:ran", &"b5:test_system"]:
		var system := Content.instantiate(id) as System
		add_child_autofree(system)
		var found := system.find_children("*", "SpaceBackdrop", true, false)
		assert_eq(found.size(), 1, id)
		assert_has((found[0] as SpaceBackdrop).nebulae, nebula, id)
