extends GutTest
## server.cfg: the file a dedicated server reads its settings from (boot/server_config.gd).

const DIR := "user://test_server_config"


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)


func after_each() -> void:
	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(file))


func _write(file: String, text: String) -> String:
	var path := DIR.path_join(file)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
	return path


func test_default_path_is_beside_the_exported_executable() -> void:
	assert_eq(ServerConfig.default_path(true, "/opt/itf/itf.x86_64", "/src/ITF/"),
			"/opt/itf/server.cfg", "an export keeps it next to the executable")


func test_default_path_is_the_project_folder_from_the_editor() -> void:
	assert_eq(ServerConfig.default_path(false, "/home/me/godot/bin/godot", "/src/ITF/"),
			"/src/ITF/server.cfg", "from source, the editor's binary is not the place")


func test_missing_file_gives_no_flags_and_no_problems() -> void:
	var result := ServerConfig.read(DIR.path_join("absent.cfg"))
	assert_eq(result.flags, PackedStringArray())
	assert_eq(result.problems, PackedStringArray())


func test_values_become_flags_with_their_types() -> void:
	var path := _write("values.cfg", "[server]\ngame = \"Epsilon\"\nport = 3000\nautosave = 0.5\n" +
			"pause_when_empty = false\nno_save = true\n")
	var flags: PackedStringArray = ServerConfig.read(path).flags
	assert_true("--game=Epsilon" in flags)
	assert_true("--port=3000" in flags)
	assert_true("--autosave=0.5" in flags)
	assert_true("--pause-when-empty=off" in flags, "a false pause_when_empty is off, the flag's own value")
	assert_true("--no-save" in flags, "a true bool is the bare flag")


func test_false_bool_adds_no_flag() -> void:
	var path := _write("false_bool.cfg", "[server]\nno_save = false\n")
	assert_eq(ServerConfig.read(path).flags, PackedStringArray(), "no_save = false is the default: no flag")


func test_password_keeps_equals_signs() -> void:
	var path := _write("password.cfg", "[server]\npassword = \"a=b c\"\n")
	var options := LaunchOptions.parse(ServerConfig.read(path).flags)
	assert_eq(options.password, "a=b c", "only the first = splits the flag from its value")


func test_mode_flags_cannot_come_from_the_file() -> void:
	var path := _write("mode.cfg", "[server]\ntestserver = true\nserver = true\n")
	var result := ServerConfig.read(path)
	assert_eq(result.flags, PackedStringArray(), "a mode flag is not a setting")
	assert_true("unknown setting testserver" in result.problems)
	assert_true("unknown setting server" in result.problems)


func test_bad_values_reach_the_command_line_checks() -> void:
	var path := _write("bad.cfg", "[server]\nport = 70000\n")
	var options := LaunchOptions.parse(ServerConfig.read(path).flags)
	assert_eq(options.port, LaunchOptions.DEFAULT_PORT, "an out of range port is refused")
	assert_true("--port=70000" in options.unknown, "and logged as ignored, as on the command line")


func test_arrays_and_other_sections_are_reported() -> void:
	var path := _write("sections.cfg", "[server]\nworld = [\"a\"]\n\n[other]\nport = 1\n")
	var result := ServerConfig.read(path)
	assert_true("world must be a single value" in result.problems)
	assert_true("unknown section [other]" in result.problems)


func test_command_line_overrides_the_file() -> void:
	var path := _write("override.cfg", "[server]\nport = 3000\n")
	var args: PackedStringArray = ServerConfig.read(path).flags + PackedStringArray(["--server", "--port=3100"])
	assert_eq(LaunchOptions.parse(args).port, 3100, "later arguments win")


func test_default_text_parses_to_the_defaults() -> void:
	var path := DIR.path_join("default.cfg")
	assert_eq(ServerConfig.write_default_if_missing(path), OK)
	var result := ServerConfig.read(path)
	assert_eq(result.problems, PackedStringArray(), "the file it writes reads cleanly")
	var options := LaunchOptions.parse(PackedStringArray(["--server"]) + result.flags)
	var plain := LaunchOptions.parse(PackedStringArray(["--server"]))
	assert_eq(options.game_name, plain.game_name)
	assert_eq(options.port, plain.port)
	assert_eq(options.max_rewind_ms, plain.max_rewind_ms)
	assert_eq(options.pause_when_empty, plain.pause_when_empty)
	assert_eq(options.quiet_ticks, plain.quiet_ticks)
	assert_eq(options.merit_rate, plain.merit_rate)
	assert_eq(options.world, plain.world)
	assert_eq(options.autosave_minutes, plain.autosave_minutes)
	assert_eq(options.absent_players, plain.absent_players)
	assert_eq(options.absent_grace_minutes, plain.absent_grace_minutes)
	assert_eq(options.ledger_days, plain.ledger_days)
	assert_eq(options.unknown, PackedStringArray(), "nothing in the default file is ignored")


func test_writing_defaults_never_overwrites_a_file() -> void:
	var path := _write("keep.cfg", "[server]\nport = 3000\n")
	assert_eq(ServerConfig.write_default_if_missing(path), OK)
	assert_eq(LaunchOptions.parse(PackedStringArray(["--server"]) + ServerConfig.read(path).flags).port, 3000,
			"an existing file is kept as it is")


func test_config_flag_sets_the_path() -> void:
	var options := LaunchOptions.parse(PackedStringArray(["--server", "--config=/srv/itf.cfg"]))
	assert_eq(options.config_path, "/srv/itf.cfg")
	assert_eq(options.unknown, PackedStringArray(), "--config is a known flag")


func test_discord_settings_reach_the_options() -> void:
	var path := _write("discord.cfg", "[server]\ndiscord_token_file = \"/etc/itf/token\"\n" +
			"discord_guild = \"123456789012345678\"\ndiscord_admins = \"111,222\"\n" +
			"discord_webhook_file = \"/etc/itf/hook\"\n")
	var options := LaunchOptions.parse(PackedStringArray(["--server"]) + ServerConfig.read(path).flags)
	assert_eq(options.discord_token_file, "/etc/itf/token")
	assert_eq(options.discord_guild, "123456789012345678")
	assert_eq(options.discord_admins, PackedStringArray(["111", "222"]))
	assert_eq(options.discord_webhook_file, "/etc/itf/hook")
	assert_true(options.wants_discord_bot(), "a token file turns the bot on")
	assert_eq(options.unknown, PackedStringArray())


func test_public_address_reaches_the_options() -> void:
	var path := _write("address.cfg", "[server]\npublic_address = \"game.example.org:2258\"\n")
	var options := LaunchOptions.parse(ServerConfig.read(path).flags + PackedStringArray(["--server"]))
	assert_eq(options.public_address, "game.example.org:2258")
	assert_eq(LaunchOptions.parse(PackedStringArray(["--server", "--public-address=10.0.0.1"])).public_address, "10.0.0.1")


func test_discord_bot_is_off_without_a_token_file() -> void:
	assert_false(LaunchOptions.parse(PackedStringArray(["--server"])).wants_discord_bot())
	assert_false(LaunchOptions.parse(PackedStringArray(["--testserver", "--discord-token-file=/t"])).wants_discord_bot(),
			"only a dedicated server runs the bot")


func test_discord_flags_take_numeric_ids_only() -> void:
	var options := LaunchOptions.parse(PackedStringArray(["--server", "--discord-guild=abc", "--discord-admins=111,x"]))
	assert_eq(options.discord_guild, "")
	assert_eq(options.discord_admins, PackedStringArray())
	assert_true("--discord-guild=abc" in options.unknown)
	assert_true("--discord-admins=111,x" in options.unknown)


func test_token_is_read_from_a_file_not_the_command_line() -> void:
	var options := LaunchOptions.parse(PackedStringArray(["--server", "--discord-token-file=/etc/itf/token"]))
	assert_eq(options.discord_token_file, "/etc/itf/token")
	assert_false("discord_token" in options.unknown)


func test_a_command_line_flag_overrides_the_file_and_the_file_is_not_written() -> void:
	var text := "[server]\nscenario = \"b5:sandbox\"\nport = 3000\n"
	var path := _write("override.cfg", text)
	var options := LaunchOptions.parse(ServerConfig.read(path).flags +
			PackedStringArray(["--server", "--scenario=b5:pve", "--port=3100"]))
	assert_eq(options.scenario, &"b5:pve", "the flag wins over the file")
	assert_eq(options.port, 3100, "and so does a port flag")
	assert_eq(FileAccess.get_file_as_string(path), text, "flags are never written back to server.cfg")


func test_a_commented_out_setting_counts_as_present() -> void:
	var text := "[server]\nport = 3000\n; password = \"\"\n"
	var missing := ServerConfig.missing_keys(text)
	assert_false(missing.has("port"), "a set setting is present")
	assert_false(missing.has("password"), "a commented-out setting is present too")
	assert_true(missing.has("game"), "an absent setting is missing")
	assert_true(missing.has("public_address"))


func test_a_key_is_not_matched_by_a_longer_name() -> void:
	var missing := ServerConfig.missing_keys("[server]\npublic_address = \"x\"\n")
	assert_true(missing.has("port"), "public_address does not mean port")


func test_a_complete_default_file_has_nothing_missing() -> void:
	assert_eq(ServerConfig.missing_keys(ServerConfig.default_text()), PackedStringArray())


func test_add_missing_appends_only_what_is_missing_and_keeps_the_rest() -> void:
	var text := "[server]\ngame = \"Mine\"\nport = 3000\n"
	var path := _write("add.cfg", text)
	var result := ServerConfig.add_missing(path)
	assert_eq(result.error, OK)
	assert_false(result.added.has("port"))
	assert_true(result.added.has("password"), "a commented-out option is added commented out")
	var after := FileAccess.get_file_as_string(path)
	assert_true(after.begins_with(text), "every existing line is kept as it was")
	assert_true(after.contains("; password = \"\""))
	assert_eq(ServerConfig.read(path).flags.count("--port=3000"), 1, "the file's own port still applies")
	assert_eq(ServerConfig.add_missing(path).added, PackedStringArray(), "a second run adds nothing")


func test_add_missing_leaves_a_complete_file_alone() -> void:
	var path := _write("complete.cfg", ServerConfig.default_text())
	var before := FileAccess.get_file_as_string(path)
	assert_eq(ServerConfig.add_missing(path).added, PackedStringArray())
	assert_eq(FileAccess.get_file_as_string(path), before, "nothing is written when nothing is missing")


func test_add_missing_adds_the_section_when_there_is_none() -> void:
	var path := _write("bare.cfg", "; just a comment\n")
	var result := ServerConfig.add_missing(path)
	assert_eq(result.error, OK)
	assert_true(result.added.has("port"))
	assert_true(ServerConfig.missing_keys(FileAccess.get_file_as_string(path)).is_empty(),
			"the appended file has every setting")
	assert_eq(LaunchOptions.parse(PackedStringArray(["--server"]) + ServerConfig.read(path).flags).port, 2258)
