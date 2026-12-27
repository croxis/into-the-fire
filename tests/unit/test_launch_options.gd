extends GutTest
## Command-line parsing for run modes.

const Mode := LaunchOptions.Mode


func test_no_flags_is_client() -> void:
	var o := LaunchOptions.parse(PackedStringArray())
	assert_eq(o.mode, Mode.CLIENT)
	assert_true(o.has_ui())


func test_server_flag_is_dedicated_with_settings() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--server", "--game=Epsilon", "--password=pw", "--port=3000"]))
	assert_eq(o.mode, Mode.DEDICATED)
	assert_false(o.has_ui())
	assert_eq(o.game_name, "Epsilon")
	assert_eq(o.password, "pw")
	assert_eq(o.port, 3000, "port is an int, not the raw string")


func test_dedicated_feature_is_dedicated() -> void:
	var o := LaunchOptions.parse(PackedStringArray(), false, true)
	assert_eq(o.mode, Mode.DEDICATED)


func test_headless_without_flags_is_dedicated() -> void:
	var o := LaunchOptions.parse(PackedStringArray(), true)
	assert_eq(o.mode, Mode.DEDICATED)


func test_headless_test_server_keeps_its_mode() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--testserver"]), true)
	assert_eq(o.mode, Mode.TEST_SERVER)


func test_test_player() -> void:
	assert_eq(LaunchOptions.parse(PackedStringArray(["--testplayer"])).mode, Mode.TEST_PLAYER)


func test_values_may_contain_equals() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--password=a=b"]))
	assert_eq(o.password, "a=b")


func test_test_player_joins_localhost_by_default() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--testplayer"]))
	assert_eq(o.host, "127.0.0.1")


func test_host_flag_sets_join_address() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--testplayer", "--host=192.168.1.20"]))
	assert_eq(o.host, "192.168.1.20")
	assert_does_not_have(o.unknown, "--host")


func test_empty_host_keeps_default() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--testplayer", "--host="]))
	assert_eq(o.host, LaunchOptions.DEFAULT_HOST)


func test_bad_port_keeps_default() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--server", "--port=abc"]))
	assert_eq(o.port, LaunchOptions.DEFAULT_PORT)
	assert_has(o.unknown, "--port=abc")


func test_xr_flag() -> void:
	assert_true(LaunchOptions.parse(PackedStringArray(["--xr_mode"])).xr)


func test_unknown_flags_are_reported() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--bogus", "stray"]))
	assert_has(o.unknown, "--bogus")
	assert_has(o.unknown, "stray")
	assert_eq(o.mode, Mode.CLIENT)


func test_test_player_can_pick_a_wing() -> void:
	# PvE players pick a wing of the carrier's air group (owner, 2026-12-15);
	# the server checks it. None: the server puts them in the smallest.
	var o := LaunchOptions.parse(PackedStringArray(["--testplayer", "--faction=Babylon 5",
			"--wing=Beta Wing"]))
	assert_eq(o.wing, "Beta Wing")
	assert_eq(o.unknown, PackedStringArray())
	assert_eq(LaunchOptions.parse(PackedStringArray(["--testplayer"])).wing, "")


func test_test_player_can_pick_a_faction() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--testplayer", "--faction=Babylon 5"]))
	assert_eq(o.faction, "Babylon 5")
	assert_eq(o.unknown.size(), 0)
	assert_eq(LaunchOptions.parse(PackedStringArray(["--testplayer"])).faction, "",
			"no faction: wait in the join menu")


func test_test_player_can_pick_a_spawn_point() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--testplayer", "--faction=Babylon 5",
			"--spawn-at=EASS Hyperion"]))
	assert_eq(o.spawn_at, "EASS Hyperion")
	assert_eq(o.unknown.size(), 0)
	assert_eq(LaunchOptions.parse(PackedStringArray(["--testplayer"])).spawn_at, "",
			"none: the first spawn point")


## restart_args: the arguments for restarting the game with XR on or off.

func test_restart_into_xr_adds_the_engine_flag() -> void:
	var args := LaunchOptions.restart_args(PackedStringArray(["--testserver"]), true, "", true)
	assert_eq(args, PackedStringArray(["--testserver", "--xr-mode", "on"]))


func test_restart_out_of_xr_has_no_engine_flag() -> void:
	# The engine consumed --xr-mode, so it isn't in the current arguments.
	var args := LaunchOptions.restart_args(PackedStringArray(["--testserver"]), false, "", true)
	assert_eq(args, PackedStringArray(["--testserver"]))


func test_restart_drops_the_old_game_xr_flag() -> void:
	var args := LaunchOptions.restart_args(PackedStringArray(["--xr_mode"]), false, "", true)
	assert_eq(args, PackedStringArray(), "otherwise it would restart into the XR hint and quit")


func test_restart_from_source_keeps_the_project_path() -> void:
	# The engine consumes --path too; a source run needs it to find the project again.
	var args := LaunchOptions.restart_args(PackedStringArray(), true, "/home/me/ITF", false)
	assert_eq(args, PackedStringArray(["--path", "/home/me/ITF", "--xr-mode", "on"]))


# Discord rich presence runs only where a player is looking at a screen.

func test_discord_runs_for_a_client_with_a_screen() -> void:
	assert_true(LaunchOptions.parse(PackedStringArray()).wants_discord())
	assert_true(LaunchOptions.parse(PackedStringArray(["--testserver"])).wants_discord())


func test_no_discord_on_a_dedicated_server() -> void:
	assert_false(LaunchOptions.parse(PackedStringArray(["--server"])).wants_discord())
	assert_false(LaunchOptions.parse(PackedStringArray(), false, true).wants_discord(), "dedicated_server export")


func test_no_discord_when_headless() -> void:
	# A headless test player still has a menu, but nobody to show presence for.
	assert_false(LaunchOptions.parse(PackedStringArray(["--testplayer"]), true).wants_discord())
	assert_false(LaunchOptions.parse(PackedStringArray(), true).wants_discord())


func test_no_discord_when_its_extension_did_not_load() -> void:
	# A missing system library (CI lacked libatomic) leaves the Discord classes undefined.
	assert_false(LaunchOptions.parse(PackedStringArray()).wants_discord(false))


func test_entry_does_not_need_discord_to_compile() -> void:
	# A preload makes entry.gd fail to compile, and nothing boots, when Discord is missing.
	var preloaded: Array[String] = []
	for value in (load("res://entry.gd") as Script).get_script_constant_map().values():
		if value is Resource:
			preloaded.append(value.resource_path)
	assert_does_not_have(preloaded, "res://discord.gd")


func test_launch_flag_for_automated_flight_tests() -> void:
	# --testplayer --faction=X --launch: board, then launch, with no menu clicks.
	var options := LaunchOptions.parse(PackedStringArray(["--testplayer", "--faction=Babylon 5", "--launch"]))
	assert_true(options.launch)
	assert_false("--launch" in options.unknown)
	assert_false(LaunchOptions.parse(PackedStringArray(["--testplayer"])).launch)


# Window title: which window is which when a host and clients run side by side.

func test_window_title_names_the_role_and_player() -> void:
	assert_eq(LaunchOptions.window_title("Into The Fire", "Host", "Test Host"),
			"Into The Fire [Host: Test Host]")
	assert_eq(LaunchOptions.window_title("Into The Fire", "Client", "Test Player"),
			"Into The Fire [Client: Test Player]")


func test_window_title_without_a_player_name() -> void:
	assert_eq(LaunchOptions.window_title("Into The Fire", "Client", ""), "Into The Fire [Client]")


func test_test_players_can_fly_a_pattern() -> void:
	var options := LaunchOptions.parse(PackedStringArray(["--testplayer", "--faction=Babylon 5", "--launch", "--fly"]))
	assert_true(options.fly)
	assert_false("--fly" in options.unknown)
	var gunner := LaunchOptions.parse(PackedStringArray(["--testplayer", "--faction=Babylon 5", "--gun"]))
	assert_true(gunner.gun)
	assert_false("--gun" in gunner.unknown)
	var docker := LaunchOptions.parse(PackedStringArray(["--testplayer", "--faction=Babylon 5", "--launch", "--dock"]))
	assert_true(docker.dock)
	assert_false("--dock" in docker.unknown)
	var jumper := LaunchOptions.parse(PackedStringArray(["--testplayer", "--faction=Babylon 5", "--launch", "--jump"]))
	assert_true(jumper.jump)
	assert_false("--jump" in jumper.unknown)
	var runner := LaunchOptions.parse(PackedStringArray(["--testplayer", "--faction=Babylon 5", "--launch", "--fly-out"]))
	assert_true(runner.fly_out)
	assert_false("--fly-out" in runner.unknown)


func test_any_mode_can_log_offsets_from_babylon_5() -> void:
	var options := LaunchOptions.parse(PackedStringArray(["--server", "--frame-log"]))
	assert_true(options.frame_log)
	assert_false("--frame-log" in options.unknown)
	assert_false(LaunchOptions.parse(PackedStringArray(["--server"])).frame_log)


func test_test_players_can_have_their_own_names() -> void:
	# Two test players at once: the server refuses a second login by one name.
	var options := LaunchOptions.parse(PackedStringArray(["--testplayer", "--name=Test Player 2"]))
	assert_eq(options.player_name, "Test Player 2")
	assert_eq(LaunchOptions.parse(PackedStringArray(["--testplayer"])).player_name, "Test Player")
	assert_false("--name=Test Player 2" in options.unknown)


func test_a_host_can_pick_a_scenario() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--testserver", "--scenario=b5:pvp"]))
	assert_eq(o.scenario, &"b5:pvp")
	assert_eq(o.unknown, PackedStringArray())
	assert_eq(LaunchOptions.parse(PackedStringArray(["--server"])).scenario, &"", "empty: Galaxy's default")


func test_the_test_server_plays_testbox_by_default() -> void:
	# Owner 2026-12-12: Testbox is the default for gameplay testing.
	assert_eq(LaunchOptions.parse(PackedStringArray(["--testserver"])).scenario, &"b5:testbox")
	assert_eq(LaunchOptions.parse(PackedStringArray(["--testserver", "--scenario=b5:sandbox"])).scenario,
			&"b5:sandbox", "a chosen one still wins")


func test_music_plays_for_a_player_with_a_screen() -> void:
	assert_true(LaunchOptions.parse(PackedStringArray()).wants_music())
	assert_true(LaunchOptions.parse(PackedStringArray(["--name=Ana"])).wants_music(),
			"a name alone is not a test flag")


func test_test_flags_turn_music_off() -> void:
	for args in [["--testserver"], ["--testplayer"], ["--testplayer", "--faction=Babylon 5"],
			["--testplayer", "--launch", "--fire"], ["--testserver", "--frame-log"]]:
		var o := LaunchOptions.parse(PackedStringArray(args))
		assert_true(o.testing, "%s is a test run" % str(args))
		assert_false(o.wants_music(), "%s has no music" % str(args))


func test_dedicated_server_has_no_music() -> void:
	assert_false(LaunchOptions.parse(PackedStringArray(["--server"])).wants_music())


func test_an_empty_server_pauses_by_default() -> void:
	assert_true(LaunchOptions.parse(PackedStringArray(["--server"])).pause_when_empty)
	assert_true(LaunchOptions.parse(PackedStringArray(["--server", "--pause-when-empty"])).pause_when_empty)
	var off := LaunchOptions.parse(PackedStringArray(["--server", "--pause-when-empty=off"]))
	assert_false(off.pause_when_empty)
	assert_eq(off.unknown.size(), 0)


func test_test_runs_do_not_pause_unless_told_to() -> void:
	assert_false(LaunchOptions.parse(PackedStringArray(["--testserver"])).pause_when_empty)
	assert_false(LaunchOptions.parse(PackedStringArray(["--server", "--frame-log"])).pause_when_empty)
	assert_true(LaunchOptions.parse(PackedStringArray(["--server", "--frame-log", "--pause-when-empty=on"])).pause_when_empty)


func test_a_bad_pause_value_keeps_the_default_and_is_reported() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--server", "--pause-when-empty=maybe"]))
	assert_true(o.pause_when_empty)
	assert_has(o.unknown, "--pause-when-empty=maybe")


func test_systems_without_a_player_run_slower_unless_told_not_to() -> void:
	assert_eq(LaunchOptions.parse(PackedStringArray([])).quiet_ticks, ZoneStepper.QUIET_TICKS, "from the menu too")
	var o := LaunchOptions.parse(PackedStringArray(["--server", "--quiet-ticks=1"]))
	assert_eq(o.quiet_ticks, 1)
	assert_eq(o.unknown.size(), 0)


func test_a_bad_quiet_rate_keeps_the_default_and_is_reported() -> void:
	for bad in ["0", "7", "-1", "slow", ""]:
		var o := LaunchOptions.parse(PackedStringArray(["--server", "--quiet-ticks=" + bad]))
		assert_eq(o.quiet_ticks, ZoneStepper.QUIET_TICKS)
		assert_has(o.unknown, "--quiet-ticks=" + bad)


func test_a_dedicated_server_saves_its_world_by_default() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--server"]))
	assert_eq(o.save_path(), "user://saves/default.sqlite")
	assert_eq(o.autosave_minutes, 10.0)


func test_save_dir_and_world_name_where_a_world_is_saved() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--server", "--save-dir=/srv/itf", "--world=epsilon_3"]))
	assert_eq(o.save_path(), "/srv/itf/epsilon_3.sqlite")
	assert_true(o.unknown.is_empty())


func test_test_modes_save_only_when_given_a_save_dir() -> void:
	assert_eq(LaunchOptions.parse(PackedStringArray(["--testserver"])).save_path(), "")
	assert_eq(LaunchOptions.parse(PackedStringArray()).save_path(), "", "the menu picks a world itself")
	assert_eq(LaunchOptions.parse(PackedStringArray()).worlds_dir(), "user://saves", "from this folder")
	assert_eq(LaunchOptions.parse(PackedStringArray(["--save-dir=/tmp/s"])).worlds_dir(), "/tmp/s")
	assert_eq(LaunchOptions.parse(PackedStringArray(["--testserver", "--save-dir=/tmp/s"])).save_path(),
			"/tmp/s/default.sqlite")


func test_a_world_name_is_a_plain_file_name() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--server", "--world=../../etc/passwd"]))
	assert_eq(o.save_path(), "user://saves/default.sqlite", "refused, the default kept")
	assert_has(o.unknown, "--world=../../etc/passwd")


func test_autosave_minutes_and_off() -> void:
	assert_eq(LaunchOptions.parse(PackedStringArray(["--server", "--autosave=2.5"])).autosave_minutes, 2.5)
	assert_eq(LaunchOptions.parse(PackedStringArray(["--server", "--autosave=0"])).autosave_minutes, 0.0)
	var bad := LaunchOptions.parse(PackedStringArray(["--server", "--autosave=-1"]))
	assert_eq(bad.autosave_minutes, 10.0)
	assert_has(bad.unknown, "--autosave=-1")


func test_a_world_name_with_a_newline_is_refused() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--server", "--world=smoke\n"]))
	assert_eq(o.world, "default")


func test_absent_players_and_their_grace() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--server"]))
	assert_eq(o.absent_players, AbsentPlayers.Mode.DOCK, "docked by default")
	assert_eq(o.absent_grace_minutes, 5.0)
	o = LaunchOptions.parse(PackedStringArray(["--server", "--absent-players=ai", "--absent-grace=0.5"]))
	assert_eq(o.absent_players, AbsentPlayers.Mode.AI)
	assert_eq(o.absent_grace_minutes, 0.5)
	assert_eq(o.unknown, PackedStringArray())
	var bad := LaunchOptions.parse(PackedStringArray(["--server", "--absent-players=eject", "--absent-grace=-2"]))
	assert_eq(bad.absent_players, AbsentPlayers.Mode.DOCK)
	assert_eq(bad.absent_grace_minutes, 5.0)
	assert_has(bad.unknown, "--absent-players=eject")
	assert_has(bad.unknown, "--absent-grace=-2")


func test_ledger_days_keeps_everything_unless_given_whole_days() -> void:
	assert_eq(LaunchOptions.parse(PackedStringArray(["--server"])).ledger_days, 0, "0: kept for good")
	var o := LaunchOptions.parse(PackedStringArray(["--server", "--ledger-days=30"]))
	assert_eq(o.ledger_days, 30)
	assert_eq(o.unknown, PackedStringArray())
	# A number that would wrap could put the cutoff in the future: archive it all.
	for bad in ["-1", "1.5", "", "99999999999999999"]:
		o = LaunchOptions.parse(PackedStringArray(["--server", "--ledger-days=" + bad]))
		assert_eq(o.ledger_days, 0)
		assert_has(o.unknown, "--ledger-days=" + bad)


func test_trade_flag_for_the_join_smoke() -> void:
	var options := LaunchOptions.parse(PackedStringArray(["--testplayer", "--faction=Babylon 5", "--launch", "--trade"]))
	assert_true(options.trade)
	assert_false("--trade" in options.unknown)


func test_no_save_keeps_the_world_out_of_the_save_folder() -> void:
	assert_false(LaunchOptions.parse(PackedStringArray(["--server"])).no_save)
	var o := LaunchOptions.parse(PackedStringArray(["--server", "--no-save"]))
	assert_true(o.no_save)
	assert_eq(o.save_path(), "")
	assert_true(o.unknown.is_empty())
	assert_true(LaunchOptions.parse(PackedStringArray(["--no-save"])).no_save, "the menu too")


func test_no_save_wins_over_the_flags_that_say_where() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--testserver", "--no-save", "--save-dir=/tmp/s", "--world=a"]))
	assert_eq(o.save_path(), "")
	assert_eq(o.worlds_dir(), "/tmp/s", "a dump, which only reads, still looks there")


func test_log_detail_is_off_by_default() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--server"]))
	assert_eq(o.log_detail.size(), 0)


func test_log_detail_alone_shows_every_category() -> void:
	for flag: String in ["--log-detail", "--log-detail="]:
		var o := LaunchOptions.parse(PackedStringArray([flag]))
		assert_eq_deep(o.log_detail, Log.Category.values())
		assert_eq(o.unknown.size(), 0)


func test_log_detail_takes_a_list_of_categories() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--log-detail=ships,crew"]))
	assert_eq_deep(o.log_detail, [Log.Category.SHIPS, Log.Category.CREW])
	assert_eq(o.unknown.size(), 0)


func test_unknown_log_detail_category_is_reported_and_the_rest_kept() -> void:
	var o := LaunchOptions.parse(PackedStringArray(["--log-detail=crew,bogus"]))
	assert_eq_deep(o.log_detail, [Log.Category.CREW])
	assert_eq(o.unknown, PackedStringArray(["--log-detail=bogus"]))


func test_log_detail_is_not_a_test_flag() -> void:
	assert_false(LaunchOptions.parse(PackedStringArray(["--log-detail"])).testing)
