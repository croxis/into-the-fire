class_name SceneBatchLoader
extends RefCounted
## Loads several scenes in the background, one after another on a worker thread.
## Call [method poll] once a frame until [method is_done]; [member scenes] then
## holds every result.
##
## One at a time, without sub-threads, because loading in parallel deadlocks
## Godot (seen 2026-12-13, 4.8): a thread compiling a script holds the script
## lock while a preload in it waits for another thread's load, and that load
## waits for the lock to compile a script of its own. Most server boots hung.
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

var _waiting := PackedStringArray()  # Not asked for yet, in order.
var _loading := ""  # The path being loaded, or "".


func _init(p_paths: PackedStringArray) -> void:
	for path in p_paths:
		if path in paths:
			continue
		paths.append(path)
		# Checked first: requesting a missing file prints engine errors.
		if ResourceLoader.exists(path, "PackedScene"):
			_waiting.append(path)
		else:
			_fail(path)
	_load_next()


func is_done() -> bool:
	return _loading == "" and _waiting.is_empty()


## Collects the scene being loaded once it has finished, starts the next, and
## returns the overall progress, 0 to 1.
func poll() -> float:
	if paths.is_empty():
		return 1.0
	var progress := [0.0]
	if _loading != "":
		match ResourceLoader.load_threaded_get_status(_loading, progress):
			ResourceLoader.THREAD_LOAD_LOADED:
				_finish(ResourceLoader.load_threaded_get(_loading) as PackedScene)
			ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				return (scenes.size() + float(progress[0])) / paths.size()
			ResourceLoader.THREAD_LOAD_FAILED:
				_finish(null)
			_:
				# Someone else collected it (ContentRegistry waits on a load in
				# flight rather than load() it). Take it from the cache, or, if
				# nothing kept it, ask for it again.
				if ResourceLoader.has_cached(_loading):
					_finish(ResourceLoader.load(_loading) as PackedScene)
				elif ResourceLoader.load_threaded_request(_loading, "PackedScene") != OK:
					_finish(null)
	return float(scenes.size()) / paths.size()


## Takes [param scene] (null: it failed) as the one being loaded, and starts the next.
func _finish(scene: PackedScene) -> void:
	if scene:
		scenes[_loading] = scene
	else:
		_fail(_loading)
	_loading = ""
	_load_next()


func _load_next() -> void:
	while _loading == "" and not _waiting.is_empty():
		var path := _waiting[0]
		_waiting.remove_at(0)
		if ResourceLoader.load_threaded_request(path, "PackedScene") == OK:
			_loading = path
		else:
			_fail(path)


func _fail(path: String) -> void:
	failed.append(path)
	scenes[path] = null
