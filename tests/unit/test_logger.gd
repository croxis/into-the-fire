extends GutTest
## The game log's line prefix: who logged it and, once ticks run, at which tick.

const GameLog := preload("res://logger.gd")


func test_prefix_has_the_role_and_tick_while_ticking() -> void:
	assert_eq(GameLog.prefix("SERVER", 1234), "SERVER @1234")
	assert_eq(GameLog.prefix("123456", 0), "123456 @0")


func test_prefix_has_no_tick_before_ticks_run() -> void:
	assert_eq(GameLog.prefix("SERVER", -1), "SERVER")


func test_offline_prefix_is_empty() -> void:
	assert_eq(GameLog.prefix("", -1), "")


func test_logging_with_no_multiplayer_peer_is_no_error() -> void:
	# As the game quits: the network has let go of its peer, and the world's
	# last save still logs (WorldSaver).
	var logger: Node = autofree(GameLog.new())
	var api := SceneMultiplayer.new()
	api.multiplayer_peer = null
	logger.set_multiplayer(api)
	logger.log(["Saved at tick ", 1])
	assert_true(true, "no engine error (GUT fails the test on one)")


## A log that keeps its lines instead of printing them.
class RecordedLog extends "res://logger.gd":
	var lines: PackedStringArray = []

	func _write(line: String) -> void:
		lines.append(line)


func _recorded() -> RecordedLog:
	return autofree(RecordedLog.new())


func test_detail_is_hidden_by_default() -> void:
	var logger := _recorded()
	logger.detail(GameLog.Category.CREW, ["Ivanova sat at Helm"])
	assert_eq(logger.lines.size(), 0)


func test_detail_shows_only_for_the_categories_asked_for() -> void:
	var logger := _recorded()
	logger.shown_detail = [GameLog.Category.CREW]
	logger.detail(GameLog.Category.CREW, ["Ivanova sat at Helm"], GameLog.MessageType.SUCCESS)
	logger.detail(GameLog.Category.SHIPS, ["Adding ship"])
	assert_eq(logger.lines.size(), 1)
	assert_string_contains(logger.lines[0], "Ivanova sat at Helm")
	assert_string_contains(logger.lines[0], "✅", "it looks as any other line does")


func test_ordinary_lines_show_without_any_detail() -> void:
	var logger := _recorded()
	for type: int in [GameLog.MessageType.NONE, GameLog.MessageType.INFO, GameLog.MessageType.QUESTION,
			GameLog.MessageType.SUCCESS]:
		logger.log(["World built."], type)
	assert_eq(logger.lines.size(), 4)


func test_warnings_and_errors_always_show() -> void:
	# Even logged as detail of a hidden category.
	var logger := _recorded()
	for type: int in [GameLog.MessageType.WARNING, GameLog.MessageType.ERROR, GameLog.MessageType.PANIC]:
		logger.log(["No free seat"], type)
		logger.detail(GameLog.Category.CREW, ["No free seat"], type)
	assert_eq(logger.lines.size(), 6)


func test_every_line_starts_with_the_clock_time() -> void:
	# So a line can be matched to a screen recording or a player's notes (#101).
	var logger := _recorded()
	var before := Time.get_time_string_from_system()
	logger.log(["World built."])
	var after := Time.get_time_string_from_system()
	var clock := RegEx.create_from_string("\\d\\d:\\d\\d:\\d\\d").search(logger.lines[0])
	assert_not_null(clock, logger.lines[0])
	if clock:
		assert_true(clock.get_string() in [before, after], "this machine's own time: " + clock.get_string())
	assert_string_contains(logger.lines[0], "World built.")


func test_the_clock_line_has_the_date_and_time_zone() -> void:
	# Players' logs come from other time zones.
	var at := {"year": 2026, "month": 12, "day": 27, "hour": 16, "minute": 5, "second": 9}
	assert_eq(GameLog.clock_line(at, -480), "Clock: 2026-12-27 16:05:09, UTC-08:00")
	assert_eq(GameLog.clock_line(at, 330), "Clock: 2026-12-27 16:05:09, UTC+05:30")


func test_no_test_script_writes_into_the_games_log_folder() -> void:
	# Godot keeps only the newest few files there: test runs pushed a playtest's log out (#101).
	var starts := 0
	for folder: String in ["res://tests", "res://tests/smoke", "res://tests/lag"]:
		for file in DirAccess.get_files_at(folder):
			if file.get_extension() != "sh":
				continue
			var text := FileAccess.get_file_as_string(folder.path_join(file)).replace("\\\n", " ")
			for line in text.split("\n"):
				if "--path" in line and "--headless" in line:
					starts += 1
					assert_string_contains(line, "--log-file")
	assert_gt(starts, 5, "it found the lines that start Godot")
	for file in DirAccess.get_files_at("res://tests/unit"):
		var text := FileAccess.get_file_as_string("res://tests/unit".path_join(file)) if file.ends_with(".gd") else ""
		if "OS.create_process(" in text:
			assert_string_contains(text, '"--log-file"', file)
