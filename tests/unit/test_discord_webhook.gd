extends GutTest
## The webhook URL file (boot/discord_webhook.gd). Posting needs the network and is not unit tested.

const DIR := "user://test_discord_webhook"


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


func test_a_discord_webhook_url_is_read_without_whitespace() -> void:
	var url := "https://discord.com/api/webhooks/123/abc-DEF"
	assert_eq(DiscordWebhook.read_url(_write("hook", "  " + url + "\n")), url)


func test_anything_else_is_no_webhook() -> void:
	assert_eq(DiscordWebhook.read_url(_write("other", "https://example.org/hook")), "")
	assert_eq(DiscordWebhook.read_url(_write("empty", "")), "")
	assert_eq(DiscordWebhook.read_url(DIR.path_join("absent")), "")
	assert_eq(DiscordWebhook.read_url(""), "")


func test_the_webhook_keeps_posting_while_the_world_is_paused() -> void:
	# The world pauses with nobody connected, and the leave and pause messages go out then:
	# a node that stops with the tree would never send them.
	var hook := DiscordWebhook.new()
	hook.start("https://discord.com/api/webhooks/123/abc")
	assert_eq(hook.process_mode, Node.PROCESS_MODE_ALWAYS, "it runs on while the tree is paused")
	hook.free()
