extends GutTest
## First-launch defaults for the Steam Deck (owner, 2026-12-29). These tests
## change the player's real config (PlayerConfig, user://), so they put it
## back exactly as it was.

var _saved := {}


func _keys() -> Array:
	return [[HardwareProfile.SETUP_SECTION, HardwareProfile.DEFAULTS_KEY],
			["graphics", ShadowSettings.KEY], ["graphics", "msaa"], ["graphics", "taa"],
			["graphics", "vsync"], ["graphics", "windowed"],
			["graphics", "resolution_x"], ["graphics", "resolution_y"]]


func before_each() -> void:
	for pair in _keys():
		var section: String = pair[0]
		var key: String = pair[1]
		var had := PlayerConfig.has_section_key(section, key)
		_saved[section + "/" + key] = [had, PlayerConfig.get_config(section, key) if had else null]
		PlayerConfig.erase_section_key(section, key)


func after_each() -> void:
	for pair in _keys():
		var section: String = pair[0]
		var key: String = pair[1]
		var was: Array = _saved[section + "/" + key]
		if was[0]:
			PlayerConfig.set_config(section, key, was[1])
		else:
			PlayerConfig.erase_section_key(section, key)


func _shadows() -> Variant:
	return PlayerConfig.get_config("graphics", ShadowSettings.KEY)


func test_jupiter_and_galileo_are_decks() -> void:
	assert_true(HardwareProfile.classify_steam_deck("Valve", "Jupiter", ""))
	assert_true(HardwareProfile.classify_steam_deck("Valve", "Galileo", ""))


func test_steam_machine_is_not_a_deck() -> void:
	assert_false(HardwareProfile.classify_steam_deck("Valve", "Fremont", ""))


func test_steamdeck_zero_overrides_detection() -> void:
	assert_false(HardwareProfile.classify_steam_deck("Valve", "Jupiter", "0"))


func test_steamdeck_one_counts_only_when_dmi_is_unreadable() -> void:
	assert_true(HardwareProfile.classify_steam_deck("", "", "1"))
	assert_false(HardwareProfile.classify_steam_deck("Dell", "XPS", "1"))


func test_first_launch_on_a_deck_sets_shadows_low() -> void:
	HardwareProfile.apply_first_launch_defaults(true)
	assert_eq(_shadows(), ShadowSettings.Quality.LOW)
	assert_true(PlayerConfig.has_section_key(HardwareProfile.SETUP_SECTION, HardwareProfile.DEFAULTS_KEY))


func test_defaults_run_once() -> void:
	HardwareProfile.apply_first_launch_defaults(true)
	PlayerConfig.set_config("graphics", ShadowSettings.KEY, ShadowSettings.Quality.HIGH)
	HardwareProfile.apply_first_launch_defaults(true)
	assert_eq(_shadows(), ShadowSettings.Quality.HIGH, "the second launch keeps the player's choice")


func test_other_machines_keep_high() -> void:
	HardwareProfile.apply_first_launch_defaults(false)
	assert_false(PlayerConfig.has_section_key("graphics", ShadowSettings.KEY))
	assert_true(PlayerConfig.has_section_key(HardwareProfile.SETUP_SECTION, HardwareProfile.DEFAULTS_KEY))


func test_first_launch_sets_monitor_size_and_borderless_fullscreen() -> void:
	HardwareProfile.apply_first_launch_defaults(false)
	var size := DisplayServer.screen_get_size()
	assert_eq(PlayerConfig.get_config("graphics", "resolution_x"), size.x)
	assert_eq(PlayerConfig.get_config("graphics", "resolution_y"), size.y)
	assert_eq(PlayerConfig.get_config("graphics", "windowed"), DisplayServer.WINDOW_MODE_FULLSCREEN)


func test_saved_resolution_and_window_mode_are_kept() -> void:
	PlayerConfig.set_config("graphics", "resolution_x", 1280)
	PlayerConfig.set_config("graphics", "resolution_y", 800)
	PlayerConfig.set_config("graphics", "windowed", DisplayServer.WINDOW_MODE_WINDOWED)
	HardwareProfile.apply_first_launch_defaults(false)
	assert_eq(PlayerConfig.get_config("graphics", "resolution_x"), 1280)
	assert_eq(PlayerConfig.get_config("graphics", "resolution_y"), 800)
	assert_eq(PlayerConfig.get_config("graphics", "windowed"), DisplayServer.WINDOW_MODE_WINDOWED)


func test_existing_graphics_choice_is_kept_on_a_deck() -> void:
	PlayerConfig.set_config("graphics", "msaa", 2)
	HardwareProfile.apply_first_launch_defaults(true)
	assert_false(PlayerConfig.has_section_key("graphics", ShadowSettings.KEY),
			"a player who already chose graphics keeps High")
	assert_eq(PlayerConfig.get_config("graphics", "msaa"), 2)
