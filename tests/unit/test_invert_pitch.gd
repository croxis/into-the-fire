extends GutTest
## The "Invert pitch" toggle on the gamepad bindings screen. These tests change the
## player's real config (PlayerConfig, user://), so they put it back as it was.

var _had_key := false
var _was: Variant


func before_each() -> void:
	_had_key = PlayerConfig.has_section_key(ControllerBindings.INVERT_SECTION, ControllerBindings.INVERT_PITCH_KEY)
	_was = PlayerConfig.get_config(ControllerBindings.INVERT_SECTION, ControllerBindings.INVERT_PITCH_KEY)


func after_each() -> void:
	if _had_key:
		PlayerConfig.set_config(ControllerBindings.INVERT_SECTION, ControllerBindings.INVERT_PITCH_KEY, _was)
	else:
		PlayerConfig.erase_section_key(ControllerBindings.INVERT_SECTION, ControllerBindings.INVERT_PITCH_KEY)


func test_off_by_default_leaves_pitch_alone() -> void:
	ControllerBindings.set_invert_pitch(false)
	assert_false(ControllerBindings.invert_pitch())
	assert_almost_eq(ControllerBindings.pitch_from_axis(0.8), 0.8, 0.0001)
	assert_almost_eq(ControllerBindings.pitch_from_axis(-0.6), -0.6, 0.0001)


func test_on_flips_pitch_both_ways() -> void:
	ControllerBindings.set_invert_pitch(true)
	assert_true(ControllerBindings.invert_pitch())
	assert_almost_eq(ControllerBindings.pitch_from_axis(0.8), -0.8, 0.0001, "stick down now pitches the nose up")
	assert_almost_eq(ControllerBindings.pitch_from_axis(-0.6), 0.6, 0.0001)
	assert_almost_eq(ControllerBindings.pitch_from_axis(0.0), 0.0, 0.0001)


func test_the_setting_is_kept_in_the_config() -> void:
	ControllerBindings.set_invert_pitch(true)
	assert_eq(PlayerConfig.get_config(ControllerBindings.INVERT_SECTION, ControllerBindings.INVERT_PITCH_KEY), true)
