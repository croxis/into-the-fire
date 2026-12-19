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
