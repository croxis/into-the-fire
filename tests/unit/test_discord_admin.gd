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


func test_status_runs_for_admins_in_a_server() -> void:
	var reply := DiscordAdmin.command_reply("status", true, "111", ADMINS, "Sandbox, world default: 0 players connected, running.")
	assert_eq(reply.content, "Sandbox, world default: 0 players connected, running.")
	assert_true(reply.ephemeral, "the status is shown only to the one who asked")


func test_non_admins_are_refused() -> void:
	var reply := DiscordAdmin.command_reply("status", true, "333", ADMINS, "secret status")
	assert_eq(reply.content, "Only server admins can use this.", "the status is not shown")


func test_commands_outside_a_server_are_refused() -> void:
	var reply := DiscordAdmin.command_reply("status", false, "111", ADMINS, "secret status")
	assert_eq(reply.content, "Use /status in a server.")


func test_unknown_commands_are_refused() -> void:
	var reply := DiscordAdmin.command_reply("shutdown", true, "111", ADMINS, "")
	assert_eq(reply.content, "Unknown command.", "no other command runs, even for an admin")


func test_b5info_shows_the_info_to_admins_only() -> void:
	var info := "**Sandbox**, world default\nConnect: game.example.org:2258"
	assert_eq(DiscordAdmin.command_reply("b5info", true, "111", ADMINS, info).content, info)
	var refused := DiscordAdmin.command_reply("b5info", true, "333", ADMINS, info)
	assert_eq(refused.content, "Only server admins can use this.", "the address is not shown")
	assert_false(refused.content.contains("game.example.org"))
	assert_eq(DiscordAdmin.command_reply("b5info", false, "111", ADMINS, info).content, "Use /b5info in a server.")


func test_status_line_counts_players() -> void:
	assert_eq(DiscordAdmin.status_text("Sandbox", "default", 0, false),
			"Sandbox, world default: 0 players connected, running.")
	assert_eq(DiscordAdmin.status_text("Sandbox", "default", 1, true),
			"Sandbox, world default: 1 player connected, paused.")
