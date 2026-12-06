extends GutTest
## Reduce Flashes (owner, 2026-12-05): one setting for every flashing effect.
## These tests change the player's real config (PlayerConfig, user://), so they
## put it back exactly as it was.

var _had_key := false
var _was: Variant


func before_each() -> void:
	_had_key = PlayerConfig.has_section_key(FlashSettings.SECTION, FlashSettings.KEY)
	_was = PlayerConfig.get_config(FlashSettings.SECTION, FlashSettings.KEY)


func after_each() -> void:
	if _had_key:
		PlayerConfig.set_config(FlashSettings.SECTION, FlashSettings.KEY, _was)
	else:
		PlayerConfig.erase_section_key(FlashSettings.SECTION, FlashSettings.KEY)
	FlashSettings.apply()


func test_reduced_dims_every_gate_and_jump_point_flash() -> void:
	FlashSettings.set_reduced(true)
	assert_true(FlashSettings.reduced())
	assert_almost_eq(FlashSettings.FLARE_MATERIAL.get_shader_parameter(&"flash_strength"),
			FlashSettings.FLARE_STRENGTH, 0.001, "pylon flares, the burst and the leaving flash")
	assert_almost_eq(FlashSettings.WASHOUT_MATERIAL.get_shader_parameter(&"flash_strength"),
			FlashSettings.WASHOUT_STRENGTH, 0.001, "the whiteout near a gate")
	FlashSettings.set_reduced(false)
	assert_almost_eq(FlashSettings.FLARE_MATERIAL.get_shader_parameter(&"flash_strength"), 1.0, 0.001)
	assert_almost_eq(FlashSettings.WASHOUT_MATERIAL.get_shader_parameter(&"flash_strength"), 1.0, 0.001)


func test_the_gate_and_jump_point_use_the_shared_materials() -> void:
	# FlashSettings turns down the shared resources, so every user must share them.
	var gate: Node = load("res://ships/jump_gates/four_pylon/jump_gate.tscn").instantiate()
	for name in ["PylonFlash1", "PylonFlash2", "PylonFlash3", "PylonFlash4", "Burst"]:
		var mi := gate.get_node("Flashes/" + name) as MeshInstance3D
		assert_eq(mi.material_override, FlashSettings.FLARE_MATERIAL, name)
	assert_eq((gate.get_node("Flashes/Washout") as MeshInstance3D).material_override,
			FlashSettings.WASHOUT_MATERIAL)
	gate.free()
	assert_eq(JumpEntrance.FLASH_MATERIAL, FlashSettings.FLARE_MATERIAL, "the leaving flash")


func test_the_cockpit_flash_goes_dark_instead_of_white() -> void:
	FlashSettings.set_reduced(false)
	assert_eq(FlashSettings.cockpit_color(), Color.WHITE)
	FlashSettings.set_reduced(true)
	var c := FlashSettings.cockpit_color()
	assert_lt(c.get_luminance(), 0.1)


func test_hyperspace_reads_the_same_setting() -> void:
	FlashSettings.set_reduced(true)
	assert_true(HyperspaceVisual.reduce_flashes())
	FlashSettings.set_reduced(false)
	assert_false(HyperspaceVisual.reduce_flashes())


func test_the_gates_strobing_light_dims() -> void:
	var gate: Node = load("res://ships/jump_gates/four_pylon/jump_gate.tscn").instantiate()
	var light := gate.get_node("BurstLight") as ReducibleFlashLight
	assert_not_null(light, "BurstLight is a ReducibleFlashLight")
	FlashSettings.set_reduced(false)
	add_child_autofree(gate)
	var full := light.light_color
	FlashSettings.set_reduced(true)
	assert_almost_eq(light.light_color.r, full.r * FlashSettings.LIGHT_STRENGTH, 0.001, "live, via the group")
	assert_almost_eq(light.light_color.a, full.a, 0.001)
	FlashSettings.set_reduced(false)
	assert_almost_eq(light.light_color.r, full.r, 0.001, "and back")
