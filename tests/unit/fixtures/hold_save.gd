extends SceneTree
## A second process for test_save_lock.gd: opens the world at the path given
## after `--`, as a server does, writes what came of it to PATH.held, and keeps
## it open until it is killed (or for a minute, should the test die first).


func _initialize() -> void:
	# Loaded now, not by class name: a -s script compiles before the autoloads
	# (Content) that OpenedWorld uses are there.
	_hold.call_deferred(OS.get_cmdline_user_args()[0])


func _hold(path: String) -> void:
	var opened: RefCounted = load("res://saves/opened_world.gd").open(path)
	var file := FileAccess.open(path + ".held", FileAccess.WRITE)
	file.store_string("refused: " + opened.problem if opened.problem else "held")
	file.close()
	await create_timer(60.0).timeout
	opened.close()
	quit()
