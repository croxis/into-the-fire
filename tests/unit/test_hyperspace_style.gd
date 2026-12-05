extends GutTest
## Hyperspace styles (owner, 2026-12-05): each client picks how hyperspace looks
## from inside (graphics/hyperspace_style), classic Babylon 5 for now. Styles are
## content, so a mod can add one; an unknown or missing choice falls back to the
## classic look. Purely cosmetic: a dedicated server draws none.


func test_every_style_is_a_hyperspace_style_scene_with_an_environment() -> void:
	var ids := Content.registry.ids(&"hyperspace_style")
	assert_has(ids, HyperspaceVisual.DEFAULT_STYLE)
	for id in ids:
		var style := Content.instantiate(id) as HyperspaceStyle
		assert_not_null(style, "%s is a HyperspaceStyle scene" % id)
		if style == null:
			continue
		assert_ne(style.title, "", "%s has a title for the options menu" % id)
		var envs := style.find_children("*", "WorldEnvironment", true, false)
		assert_eq(envs.size(), 1, "%s brings its own WorldEnvironment" % id)
		style.free()


func test_classic_hides_ships_by_eye_at_3_km() -> void:
	# Owner 2026-12-05: ships fade out at 3 km. Fog by distance from the camera,
	# so it works anywhere in the huge zone.
	var style := Content.instantiate(HyperspaceVisual.DEFAULT_STYLE) as HyperspaceStyle
	var env := (style.get_node("WorldEnvironment") as WorldEnvironment).environment
	assert_true(env.fog_enabled)
	assert_eq(env.fog_mode, Environment.FOG_MODE_DEPTH)
	assert_almost_eq(env.fog_depth_end, 3000.0, 0.01)
	assert_almost_eq(env.fog_density, 1.0, 0.001, "fully hidden at the end")
	assert_eq(env.background_mode, Environment.BG_SKY, "the clouds are a sky, drawn at infinity")
	style.free()


func test_the_zone_draws_nothing_of_its_own() -> void:
	# Its look is all in the style, so a headless server loads no environment.
	var zone: Node = Content.instantiate(Zones.HYPERSPACE)
	assert_eq(zone.find_children("*", "WorldEnvironment", true, false).size(), 0)
	assert_not_null(zone.get_node_or_null("HyperspaceVisual"))
	zone.free()


func test_headless_makes_no_style() -> void:
	var visual := HyperspaceVisual.new()
	add_child_autofree(visual)
	assert_null(visual.current_style(), "tests run headless, like a dedicated server")


func test_show_style_replaces_the_one_before() -> void:
	var visual := HyperspaceVisual.new()
	add_child_autofree(visual)
	var scene := Content.registry.load_scene(HyperspaceVisual.DEFAULT_STYLE)
	visual.show_style(scene)
	var first := visual.current_style()
	assert_not_null(first)
	assert_eq(first.name, &"Style")
	visual.show_style(scene)
	assert_eq(visual.get_child_count(), 1)
	visual.show_style(null)
	assert_null(visual.current_style())
	assert_eq(visual.get_child_count(), 0)


func test_a_known_choice_is_kept() -> void:
	assert_eq(HyperspaceVisual.style_id_for("b5:hyperspace_classic"), &"b5:hyperspace_classic")


func test_no_unknown_or_wrong_choice_is_classic() -> void:
	assert_eq(HyperspaceVisual.style_id_for(null), HyperspaceVisual.DEFAULT_STYLE)
	assert_eq(HyperspaceVisual.style_id_for(""), HyperspaceVisual.DEFAULT_STYLE)
	assert_eq(HyperspaceVisual.style_id_for("b5:no_such_style"), HyperspaceVisual.DEFAULT_STYLE)
	assert_eq(HyperspaceVisual.style_id_for("b5:vortex_b5"), HyperspaceVisual.DEFAULT_STYLE, "not this kind")
	assert_eq(HyperspaceVisual.style_id_for(3), HyperspaceVisual.DEFAULT_STYLE)


func test_choices_list_every_style_by_title() -> void:
	var choices := HyperspaceVisual.style_choices()
	assert_eq(choices.size(), Content.registry.ids(&"hyperspace_style").size())
	var classic: Array = choices.filter(
			func(c: Array) -> bool: return c[0] == HyperspaceVisual.DEFAULT_STYLE)
	assert_eq(classic.size(), 1)
	assert_eq(classic[0][1], "Classic")


func test_quality_is_medium_unless_chosen() -> void:
	assert_eq(HyperspaceVisual.quality_for(HyperspaceStyle.Quality.LOW), HyperspaceStyle.Quality.LOW)
	assert_eq(HyperspaceVisual.quality_for(HyperspaceStyle.Quality.HIGH), HyperspaceStyle.Quality.HIGH)
	assert_eq(HyperspaceVisual.quality_for(null), HyperspaceStyle.Quality.MEDIUM)
	assert_eq(HyperspaceVisual.quality_for(7), HyperspaceStyle.Quality.MEDIUM, "a broken config value")
	assert_eq(HyperspaceVisual.quality_for("high"), HyperspaceStyle.Quality.MEDIUM)


func test_classic_quality_presets() -> void:
	var style := Content.instantiate(HyperspaceVisual.DEFAULT_STYLE) as ClassicHyperspace
	add_child_autofree(style)
	style.set_process(false)
	var sky := ((style.get_node("WorldEnvironment") as WorldEnvironment).environment.sky.sky_material
			as ShaderMaterial)
	var light := style.get_node("FlashLight") as DirectionalLight3D
	style.apply_settings(HyperspaceStyle.Quality.LOW, false)
	style.show_flash(1.0, 1.0, Vector3.UP)
	assert_false(light.visible, "Low: flashes don't light ships")
	assert_eq(sky.get_shader_parameter(&"octaves"), 3)
	style.apply_settings(HyperspaceStyle.Quality.MEDIUM, false)
	style.show_flash(1.0, 1.0, Vector3.UP)
	assert_true(light.visible, "Medium: they do")
	assert_eq(sky.get_shader_parameter(&"octaves"), 5)
	style.apply_settings(HyperspaceStyle.Quality.HIGH, true)
	assert_eq(sky.get_shader_parameter(&"octaves"), 6)
	assert_true(style.flashes.reduced)


func test_the_options_menu_offers_hyperspace_settings() -> void:
	# Not added to the tree: its _ready applies window settings.
	var menu: Control = load("res://ui/main_menu/main_menu.tscn").instantiate()
	menu._fill_hyperspace_options()
	var grid := menu.get_node("HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer")
	var styles: OptionButton = grid.get_node("OptionButtonHyperspaceStyle")
	assert_eq(styles.item_count, HyperspaceVisual.style_choices().size())
	var quality: OptionButton = grid.get_node("OptionButtonHyperspaceQuality")
	assert_eq(quality.item_count, HyperspaceStyle.Quality.size())
	var flashes: CheckButton = grid.get_node("CheckButtonReduceFlashes")
	assert_true(styles.item_selected.is_connected(menu._on_option_button_hyperspace_style_item_selected))
	assert_true(quality.item_selected.is_connected(menu._on_option_button_hyperspace_quality_item_selected))
	assert_true(flashes.toggled.is_connected(menu._on_check_button_reduce_flashes_toggled))
	menu.free()


func test_visuals_join_the_group_the_menu_refreshes() -> void:
	var visual := HyperspaceVisual.new()
	add_child_autofree(visual)
	assert_true(visual.is_in_group(HyperspaceVisual.GROUP))
