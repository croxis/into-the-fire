extends GutTest
## ShadowSettings: Off, Low and High (the scenes' own shadows) on the sun and
## the small lights.

var _had_key := false
var _was: Variant


func before_all() -> void:
	_had_key = PlayerConfig.has_section_key(ShadowSettings.SECTION, ShadowSettings.KEY)
	_was = PlayerConfig.get_config(ShadowSettings.SECTION, ShadowSettings.KEY, ShadowSettings.Quality.HIGH)


func after_all() -> void:
	if _had_key:
		ShadowSettings.set_quality(_was)
	else:
		PlayerConfig.erase_section_key(ShadowSettings.SECTION, ShadowSettings.KEY)
		ShadowSettings.apply()


func before_each() -> void:
	ShadowSettings.start(get_tree())
	ShadowSettings.set_quality(ShadowSettings.Quality.HIGH)


func _sun(distance: float) -> DirectionalLight3D:
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = distance
	return sun


func _lamp() -> OmniLight3D:
	var lamp := OmniLight3D.new()
	lamp.shadow_enabled = true
	return lamp


func test_high_is_the_default() -> void:
	PlayerConfig.erase_section_key(ShadowSettings.SECTION, ShadowSettings.KEY)
	assert_eq(ShadowSettings.quality(), ShadowSettings.Quality.HIGH)


func test_high_leaves_lights_as_made() -> void:
	var sun: DirectionalLight3D = add_child_autofree(_sun(2000.0))
	var lamp: OmniLight3D = add_child_autofree(_lamp())
	assert_true(sun.shadow_enabled)
	assert_eq(sun.directional_shadow_max_distance, 2000.0)
	assert_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	assert_true(lamp.shadow_enabled)


func test_low_shortens_the_sun_and_drops_small_lights() -> void:
	ShadowSettings.set_quality(ShadowSettings.Quality.LOW)
	var sun: DirectionalLight3D = add_child_autofree(_sun(2000.0))
	var lamp: OmniLight3D = add_child_autofree(_lamp())
	assert_true(sun.shadow_enabled)
	assert_eq(sun.directional_shadow_max_distance, 500.0)
	assert_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS)
	assert_false(lamp.shadow_enabled)


func test_off_has_no_shadows() -> void:
	ShadowSettings.set_quality(ShadowSettings.Quality.OFF)
	var sun: DirectionalLight3D = add_child_autofree(_sun(2000.0))
	var lamp: OmniLight3D = add_child_autofree(_lamp())
	assert_false(sun.shadow_enabled)
	assert_false(lamp.shadow_enabled)


func test_a_change_reaches_lights_already_there_and_high_restores_them() -> void:
	var viewport: SubViewport = add_child_autofree(SubViewport.new())
	var sun := _sun(1000.0)
	var lamp := _lamp()
	var unshadowed := OmniLight3D.new()
	viewport.add_child(sun)
	viewport.add_child(lamp)
	viewport.add_child(unshadowed)
	ShadowSettings.set_quality(ShadowSettings.Quality.OFF)
	assert_false(sun.shadow_enabled)
	assert_false(lamp.shadow_enabled)
	ShadowSettings.set_quality(ShadowSettings.Quality.LOW)
	assert_true(sun.shadow_enabled)
	assert_eq(sun.directional_shadow_max_distance, 500.0)
	ShadowSettings.set_quality(ShadowSettings.Quality.HIGH)
	assert_eq(sun.directional_shadow_max_distance, 1000.0)
	assert_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
	assert_true(lamp.shadow_enabled)
	assert_false(unshadowed.shadow_enabled, "High adds no shadows of its own")


func test_low_never_lengthens_a_shorter_sun() -> void:
	ShadowSettings.set_quality(ShadowSettings.Quality.LOW)
	var sun: DirectionalLight3D = add_child_autofree(_sun(100.0))
	assert_eq(sun.directional_shadow_max_distance, 100.0)


func test_the_options_menu_has_the_choice() -> void:
	# Not added to the tree: its _ready applies window settings.
	var menu: Control = preload("res://ui/main_menu/main_menu.tscn").instantiate()
	autofree(menu)
	var button := menu.find_child("OptionButtonShadows", true, false) as OptionButton
	assert_not_null(button)
	assert_eq(button.item_count, ShadowSettings.Quality.size())
	assert_true(button.item_selected.is_connected(menu._on_option_button_shadows_item_selected))
	menu._on_option_button_shadows_item_selected(1)
	assert_eq(ShadowSettings.quality(), ShadowSettings.Quality.LOW)
