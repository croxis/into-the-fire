extends Control

var loadpath
var _draw_first := false  # loadpath was just asked for.
var parent_node: Node
var make_active := false
var callback
var _batch: SceneBatchLoader
var _batch_callback: Callable
var _batches := []  # Asked for (load_scenes), not started yet: [paths, done].

@onready
var progress = $CenterContainer/VBoxContainer/ProgressBar

func _process(_delta):
	# Once Content has loaded the ships (the first frames of a server's boot), one
	# a frame: the world's ships then come from the cache.
	if _batch == null and not _batches.is_empty() and Content.ships_preloaded():
		var next: Array = _batches.pop_front()
		_batch = SceneBatchLoader.new(next[0])
		_batch_callback = next[1]
	if _batch:
		_poll_batch()
	if loadpath:
		if _draw_first:
			_draw_first = false  # Loading blocks: let a frame show this screen.
		else:
			_load_and_add()


## Loads loadpath and adds it to parent_node. On this thread: a background load
## can deadlock (SceneBatchLoader).
func _load_and_add() -> void:
	var resource := ResourceLoader.load(loadpath, "PackedScene") as PackedScene
	loadpath = null
	if resource == null:
		Log.log(["Scene load failed"], Log.MessageType.ERROR)
		return
	var new_scene := resource.instantiate()
	parent_node.add_child(new_scene)
	if make_active:
		get_tree().current_scene = new_scene
	visible = false
	Log.log(["Scene loaded"], Log.MessageType.INFO)
	if callback:
		# Clear first: the callback may start the next load, with its own callback.
		var finished = callback
		callback = null
		finished.call()


func load_scene(path, node: Node, make_active_scene: bool, show_load_screen = false, cback = null):
	Log.log(["Loading scene: ", path, " ", "make_active: ", make_active_scene, " show_load_screen: ", show_load_screen], Log.MessageType.INFO)
	loadpath = path
	_draw_first = true
	parent_node = node
	make_active = make_active_scene
	if cback:
		callback = cback
	# This extra check is for the main menu showing the loading screen, but the galaxy is prepping in the background
	if show_load_screen:
		visible = show_load_screen


## Loads [param paths], one a frame, and shows their combined
## progress; [param done] gets the finished SceneBatchLoader. Asked again before that (a
## game left while it loads, another hosted), it loads those next.
func load_scenes(paths: PackedStringArray, done: Callable) -> void:
	Log.log(["Loading ", paths.size(), " scenes"], Log.MessageType.INFO)
	_batches.append([paths, done])
	visible = true


func _poll_batch() -> void:
	progress.value = _batch.poll() * 100.0
	if not _batch.is_done():
		return
	var batch := _batch
	var done := _batch_callback
	_batch = null
	_batch_callback = Callable()
	visible = not _batches.is_empty()
	for path in batch.failed:
		Log.log(["Scene load failed: ", path], Log.MessageType.ERROR)
	Log.log(["Scenes loaded"], Log.MessageType.INFO)
	done.call(batch)

