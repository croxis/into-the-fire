extends GutTest
## Vortex styles (owner, 2026-12-05): each client picks how jump vortices look
## (graphics/vortex_style). Styles are content, so a mod can add one; an unknown
## or missing choice falls back to Babylon 5's.


func test_every_style_is_a_vortex_style_scene_with_open_and_close() -> void:
	var ids := Content.registry.ids(&"vortex_style")
	assert_has(ids, VortexVisual.DEFAULT_STYLE)
	for id in ids:
		var style := Content.instantiate(id) as VortexStyle
		assert_not_null(style, "%s is a VortexStyle scene" % id)
		if style == null:
			continue
		assert_ne(style.title, "", "%s has a title for the options menu" % id)
		var player := style.animation_player()
		assert_not_null(player, "%s has its AnimationPlayer" % id)
		if player:
			assert_true(player.has_animation(&"open") and player.has_animation(&"close"), id)
		if style.ring:
			var ring := style.ring.instantiate() as VortexRing
			assert_not_null(ring, "%s's ring is a VortexRing" % id)
			if ring:
				var rp := ring.animation_player()
				assert_true(rp != null and rp.has_animation(&"forming"), "%s's ring has \"forming\"" % id)
				ring.free()
		style.free()


func test_a_known_choice_is_kept() -> void:
	assert_eq(VortexVisual.style_id_for("b5:vortex_b5"), &"b5:vortex_b5")


func test_no_choice_is_babylon_5() -> void:
	assert_eq(VortexVisual.style_id_for(null), VortexVisual.DEFAULT_STYLE)
	assert_eq(VortexVisual.style_id_for(""), VortexVisual.DEFAULT_STYLE)


func test_an_unknown_or_wrong_kind_of_choice_is_babylon_5() -> void:
	assert_eq(VortexVisual.style_id_for("b5:no_such_style"), VortexVisual.DEFAULT_STYLE, "a removed mod's")
	assert_eq(VortexVisual.style_id_for("b5:jump_gate"), VortexVisual.DEFAULT_STYLE, "not a style")
	assert_eq(VortexVisual.style_id_for(3), VortexVisual.DEFAULT_STYLE, "a broken config value")


func test_choices_list_every_style_by_title() -> void:
	var choices := VortexVisual.style_choices()
	assert_eq(choices.size(), Content.registry.ids(&"vortex_style").size())
	var b5: Array = choices.filter(func(c: Array) -> bool: return c[0] == VortexVisual.DEFAULT_STYLE)
	assert_eq(b5.size(), 1)
	assert_eq(b5[0][1], "Babylon 5")


func test_the_options_menu_offers_every_style() -> void:
	# Not added to the tree: its _ready applies window settings.
	var menu: Control = load("res://ui/main_menu/main_menu.tscn").instantiate()
	menu._fill_vortex_styles()
	var button: OptionButton = menu.get_node(
			"HBoxContainer/VBoxContainerOption/VBoxContainerOption/GridContainer/OptionButtonVortexStyle")
	assert_eq(button.item_count, VortexVisual.style_choices().size())
	var ids := []
	for i in button.item_count:
		ids.append(button.get_item_metadata(i))
	assert_has(ids, VortexVisual.DEFAULT_STYLE)
	assert_ne(button.selected, -1, "the current choice is shown")
	menu.free()


func test_crusade_forms_with_a_ring_in_its_direction_colour() -> void:
	var scene := VortexVisual.ring_of(&"b5:vortex_crusade")
	assert_not_null(scene, "Crusade's crackling ring (owner, 2026-12-05)")
	if scene == null:
		return
	var ring := scene.instantiate() as VortexRing
	add_child_autofree(ring)
	var mesh := ring.get_node(ring.mesh) as GeometryInstance3D
	ring.show_direction(JumpVortex.Direction.ENTRY)
	var entry := (mesh as MeshInstance3D).get_surface_override_material(0)
	ring.show_direction(JumpVortex.Direction.EXIT)
	var exit := (mesh as MeshInstance3D).get_surface_override_material(0)
	assert_not_null(entry)
	assert_ne(entry, exit, "orange in, blue out")
