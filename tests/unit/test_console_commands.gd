extends GutTest
## entry.gd's debug console commands stay callable after registering. The
## command objects are RefCounted and a Callable holds no reference, so one
## nobody keeps is freed at once and its command fails in the console
## ("Cannot call method 'get_method_list' on a null value").

const NAMES: Array[String] = ["jump_open", "jump_close", "jump_exit", "npc_travel", "game_over",
		"faction_leader", "faction_score", "npc_raiders"]

var _entry: Node
var _before: Array


func before_each() -> void:
	_before = LimboConsole._commands.keys()
	_entry = load("res://entry.gd").new()


func after_each() -> void:
	for name in LimboConsole._commands.keys():
		if not _before.has(name):
			LimboConsole.unregister_command(name)
	_entry.free()


func test_registered_commands_stay_callable() -> void:
	_entry.register_console_commands(null)
	for name in NAMES:
		var command: Callable = LimboConsole._commands.get(name, Callable())
		assert_true(command.is_valid(), name + " still has an object to call")
	for name in LimboConsole._commands.keys():
		if not _before.has(name):
			assert_true(LimboConsole._commands[name].is_valid(), name + " still has an object to call")
