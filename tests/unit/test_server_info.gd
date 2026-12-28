extends GutTest
## The text the dedicated server posts to Discord (boot/server_info.gd), and the
## new/returning check a join message depends on.


func test_duration_is_hours_minutes_seconds() -> void:
	assert_eq(ServerInfo.duration_text(0), "00:00:00")
	assert_eq(ServerInfo.duration_text(3725), "01:02:05")
	assert_eq(ServerInfo.duration_text(-5), "00:00:00", "a negative time counts as none")


func test_a_day_or_more_shows_the_days() -> void:
	assert_eq(ServerInfo.duration_text(86400), "1 day 00:00:00")
	assert_eq(ServerInfo.duration_text(2 * 86400 + 3600), "2 days 01:00:00")


func test_status_block_has_the_connection_players_uptime_and_world_time() -> void:
	var text := ServerInfo.status_block("Sandbox", "default", "game.example.org:2258", 2, 3725, 90000, false)
	assert_true(text.contains("**Sandbox**, world default"))
	assert_true(text.contains("Connect: game.example.org:2258"))
	assert_true(text.contains("Players online: 2"))
	assert_true(text.contains("Uptime: 01:02:05"))
	assert_true(text.contains("World time: 1 day 01:00:00"))
	assert_true(text.contains("Server: running"))


func test_status_block_says_when_no_address_is_set() -> void:
	var text := ServerInfo.status_block("Sandbox", "default", "", 0, 0, 0, true)
	assert_true(text.contains("Connect: not set (public_address in server.cfg)"))
	assert_true(text.contains("Server: paused, nobody is connected"))


func test_the_block_never_has_a_password() -> void:
	var text := ServerInfo.status_block("Sandbox", "default", "game.example.org:2258", 0, 0, 0, false)
	assert_false(text.to_lower().contains("password"), "the password is never shown")


func test_join_messages_tell_new_players_from_returning_ones() -> void:
	assert_eq(ServerInfo.joined_text("Ann", false), "Ann joined for the first time.")
	assert_eq(ServerInfo.joined_text("Ann", true), "Ann is back.")
	assert_eq(ServerInfo.left_text("Ann"), "Ann left.")
	assert_eq(ServerInfo.paused_text(), "Server paused: nobody is connected.")


func test_a_name_is_returning_once_it_has_logged_in() -> void:
	var records := PlayerRecords.new()
	assert_true(records.record("Ann").is_empty(), "a name not yet in the world is new")
	records.log_in("Ann", "pw")
	assert_false(records.record("Ann").is_empty(), "after a login it is known: returning next time")
