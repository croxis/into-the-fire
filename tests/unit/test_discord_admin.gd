extends GutTest
## The dedicated server's Discord bot: the parts that need no network (boot/discord_admin.gd).

const DIR := "user://test_discord_admin"
var ADMINS := PackedStringArray(["111", "222"])


func before_each() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)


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
