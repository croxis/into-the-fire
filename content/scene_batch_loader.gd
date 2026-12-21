class_name SceneBatchLoader
extends RefCounted
## Loads several scenes over several frames, one each [method poll]. Call it
## once a frame until [method is_done]; [member scenes] then holds every result.
##
## On the main thread, because loading in Godot's worker pool can deadlock (4.8),
## even one scene at a time. In a pool task the engine gives every preload a
## task of its own. The thread compiling the script holds the script lock while
## it waits for that task; if another worker took it, and the preloaded scene has a
## script, that worker waits for the lock. Several scenes at once hung most
## server boots (2026-12-13), one at a time 1 to 2 in 85 (2026-12-20). On the main
## thread the preloads run in place. The screen is drawn between scenes only.
##
## The scenes are also left in Godot's resource cache for as long as they are
## referenced, so later plain [code]load()[/code] calls for them are instant.
## Keep this object (or [member scenes]) until those calls are made.

## The paths to load, each once, in the order given.
var paths := PackedStringArray()
## Path -> PackedScene, or null for a path that failed. Filled as they finish.
var scenes := {}
## Paths that could not be loaded.
var failed := PackedStringArray()

var _waiting := PackedStringArray()  # Not loaded yet, in order.


func _init(p_paths: PackedStringArray) -> void:
	for path in p_paths:
		if path in paths:
			continue
		paths.append(path)
		# Checked first: loading a missing file prints engine errors.
		if ResourceLoader.exists(path, "PackedScene"):
			_waiting.append(path)
		else:
			_fail(path)


func is_done() -> bool:
	return _waiting.is_empty()


## Loads the next scene, if any are left, and returns the overall progress, 0 to 1.
func poll() -> float:
	if paths.is_empty():
		return 1.0
	if not _waiting.is_empty():
		var path := _waiting[0]
		_waiting.remove_at(0)
		var scene := ResourceLoader.load(path, "PackedScene") as PackedScene
		if scene:
			scenes[path] = scene
		else:
			_fail(path)
	return float(scenes.size()) / paths.size()


func _fail(path: String) -> void:
	failed.append(path)
	scenes[path] = null
