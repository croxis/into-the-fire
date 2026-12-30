extends GutTest
## The Invert pitch box gamepads had before each axis had its own invert: a player who ticked
## it keeps it. These tests change the player's real config (PlayerConfig, user://), so they
## put it back as it was.

const AxisTuning := preload("res://ui/options/axis_tuning.gd")
const PAD := "Xbox Wireless Controller"

var _config: ConfigFile


func before_each() -> void:
	PlayerConfig.load_config_file()
	_config = ConfigFile.new()
	_config.parse(PlayerConfig.config_file.encode_to_text())
	PlayerConfig.erase_section_key(AxisTuning.SECTION, AxisTuning.KEY)
	PlayerConfig.set_config(AxisTuning.SECTION, AxisTuning.OLD_INVERT_PITCH_KEY, true)


func after_each() -> void:
	PlayerConfig.config_file = _config
	PlayerConfig._save_config_file()


func test_a_box_ticked_before_still_turns_a_gamepads_pitch_round() -> void:
	assert_true(AxisTuning.tuning_of(PAD, JOY_AXIS_LEFT_Y).invert)
	assert_false(AxisTuning.tuning_of(PAD, JOY_AXIS_LEFT_X).invert)
	assert_false(AxisTuning.tuning_of("VKBsim Gladiator EVO R", JOY_AXIS_LEFT_Y).invert, "a flight stick's own")


func test_setting_the_axis_or_a_reset_ends_it() -> void:
	AxisTuning.set_tuning(PAD, JOY_AXIS_LEFT_Y, "invert", false)
	assert_false(AxisTuning.tuning_of(PAD, JOY_AXIS_LEFT_Y).invert)
	AxisTuning.reset(PAD)
	assert_false(AxisTuning.tuning_of(PAD, JOY_AXIS_LEFT_Y).invert)
	assert_true(AxisTuning.tuning_of("PS5 Controller", JOY_AXIS_LEFT_Y).invert, "another gamepad keeps it")
