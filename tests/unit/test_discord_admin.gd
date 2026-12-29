extends GutTest
## The dedicated server's Discord bot: the parts that need no network (boot/discord_admin.gd).

const DIR := "user://test_discord_admin"
var ADMINS := PackedStringArray(["111", "222"])


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	_asked.clear()


func after_each() -> void:
	for file in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(file))


func test_token_is_read_without_surrounding_whitespace() -> void:
	var path := DIR.path_join("token")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("  abc.def-123\n")
	f.close()
	assert_eq(DiscordAdmin.read_token(path), "abc.def-123")


func test_missing_token_file_gives_no_token() -> void:
	assert_eq(DiscordAdmin.read_token(""), "")
	assert_eq(DiscordAdmin.read_token(DIR.path_join("absent")), "")


func test_only_listed_users_are_admins() -> void:
	assert_true(DiscordAdmin.is_admin("111", ADMINS))
	assert_false(DiscordAdmin.is_admin("333", ADMINS))
	assert_false(DiscordAdmin.is_admin("", ADMINS), "an empty ID is never an admin")
	assert_false(DiscordAdmin.is_admin("111", PackedStringArray()), "with no admins, nobody is")


func test_status_is_shown_to_anyone_in_a_server() -> void:
	var info := "**Sandbox**, world default\nConnect: game.example.org:2258"
	assert_eq(DiscordAdmin.command_reply("status", true, info).content, info)
	assert_true(DiscordAdmin.command_reply("status", true, info).ephemeral,
			"the reply is shown only to the one who asked")


func test_status_outside_a_server_is_refused() -> void:
	assert_eq(DiscordAdmin.command_reply("status", false, "secret").content, "Use /status in a server.",
			"a DM has no server to report on, so the text is not shown")


func test_unknown_commands_are_refused() -> void:
	assert_eq(DiscordAdmin.command_reply("shutdown", true, "").content, "Unknown command.",
			"only the names the bot knows get a reply")


# Commands with options, and those only an admin may run (#102) --------------------

var _asked := []


func _bot() -> DiscordAdmin:
	var bot: DiscordAdmin = autofree(DiscordAdmin.new())
	bot._admins = ADMINS
	bot._texts = {
		"status": func(_options: Dictionary) -> String: return "up",
		"faction_leader": func(options: Dictionary) -> String:
			_asked.append(options)
			return "done",
	}
	return bot


func test_only_an_admin_appoints_a_leader() -> void:
	var options := {"faction": "Interplanetary Expeditions", "player": "Ann"}
	for who: String in ["333", ""]:
		assert_eq(_bot().answer("faction_leader", who, true, options).content,
				"Only this server's admins can use /faction_leader.")
	assert_eq(_asked, [], "refused before anything is done")
	assert_eq(_bot().answer("faction_leader", "111", true, options).content, "done")
	assert_eq(_asked, [options])


func test_an_admin_command_outside_the_server_does_nothing() -> void:
	assert_eq(_bot().answer("faction_leader", "111", false, {}).content, "Use /faction_leader in a server.")
	assert_eq(_asked, [])


func test_status_still_needs_no_admin() -> void:
	assert_eq(_bot().answer("status", "333", true, {}).content, "up")


func test_a_command_nobody_serves_is_unknown() -> void:
	assert_eq(_bot().answer("shutdown", "111", true, {}).content, "Unknown command.")


func test_options_and_sender_are_read_from_the_interaction() -> void:
	var data := {"name": "faction_leader", "options": [{"name": "faction", "value": "Raiders"},
			{"name": "player", "value": "Ann"}]}
	assert_eq(DiscordAdmin.options_of(data), {"faction": "Raiders", "player": "Ann"})
	assert_eq(DiscordAdmin.options_of({"name": "status"}), {})
	var user := User.new(null, {"id": "111", "username": "a", "discriminator": "0", "avatar": ""})
	assert_eq(DiscordAdmin.user_id_of({"user": user}), "111")
	assert_eq(DiscordAdmin.user_id_of({}), "", "nobody: never an admin")


func test_every_command_is_registered_with_its_options() -> void:
	var made := DiscordAdmin.commands()
	assert_eq(made.map(func(c: ApplicationCommand) -> String: return c.name), ["status", "faction_leader"])
	assert_eq(made[0].options.size(), 0)
	assert_eq(made[1].options.map(func(o: Dictionary) -> Array: return [o.name, o.get("required", false)]),
			[["faction", true], ["player", false]])
	for option: Dictionary in made[1].options:
		assert_does_not_have(option.values(), null, "Discord need not accept an empty field")
	made[0] = made[0]._to_dict(true)  # As the addon's register_commands does.
	assert_true(made[0] is Dictionary)


func test_the_bot_keeps_running_while_the_world_is_paused() -> void:
	# An empty server pauses the tree. The bot's gateway is polled from _process, so a node
	# that follows the pause would go silent: no /status replies, no heartbeats.
	var admin := DiscordAdmin.new()
	assert_eq(admin.process_mode, Node.PROCESS_MODE_ALWAYS, "it runs on while the tree is paused")
	admin.free()
