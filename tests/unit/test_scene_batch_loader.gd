extends GutTest
## SceneBatchLoader: several scenes loaded in the background, one at a time,
## handed back together when every one has finished.

const SHIP := "res://ships/Ship.tscn"
const SYSTEM := "res://systems/system_template.tscn"


func _finish(batch: SceneBatchLoader) -> void:
	var frames := 0
	while not batch.is_done() and frames < 600:
		batch.poll()
		await get_tree().process_frame
		frames += 1


func test_loads_every_scene() -> void:
	var batch := SceneBatchLoader.new(PackedStringArray([SHIP, SYSTEM]))
	await _finish(batch)
	assert_true(batch.is_done())
	assert_true(batch.scenes[SHIP] is PackedScene)
	assert_true(batch.scenes[SYSTEM] is PackedScene)
	assert_eq(batch.failed, PackedStringArray())
	assert_eq(batch.poll(), 1.0, "progress when done")


func test_scenes_are_then_in_the_resource_cache() -> void:
	# What makes the later plain load() calls (ScenarioLoader.populate) cheap.
	var batch := SceneBatchLoader.new(PackedStringArray([SHIP]))
	await _finish(batch)
	assert_true(ResourceLoader.has_cached(SHIP))
	assert_eq(load(SHIP), batch.scenes[SHIP])


func test_each_path_is_loaded_once() -> void:
	var batch := SceneBatchLoader.new(PackedStringArray([SHIP, SHIP]))
	assert_eq(batch.paths, PackedStringArray([SHIP]))
	await _finish(batch)


func test_missing_scene_is_reported_not_fatal() -> void:
	var missing := "res://no/such/scene.tscn"
	var batch := SceneBatchLoader.new(PackedStringArray([missing, SHIP]))
	await _finish(batch)
	assert_true(batch.is_done())
	assert_eq(batch.failed, PackedStringArray([missing]))
	assert_null(batch.scenes[missing])
	assert_true(batch.scenes[SHIP] is PackedScene)


func test_uid_paths_work() -> void:
	var uid := ResourceUID.id_to_text(ResourceLoader.get_resource_uid(SHIP))
	var batch := SceneBatchLoader.new(PackedStringArray([uid]))
	await _finish(batch)
	assert_true(batch.scenes[uid] is PackedScene)


func test_empty_batch_is_done_at_once() -> void:
	var batch := SceneBatchLoader.new(PackedStringArray())
	assert_true(batch.is_done())
	assert_eq(batch.poll(), 1.0)


func test_a_load_someone_else_collected_still_counts() -> void:
	# ContentRegistry waits on a load in flight with load_threaded_get (a plain
	# load() of it can deadlock), which takes the result away from the batch.
	const STATION := "res://ships/earth alliance/hyperion/hyperion.tscn"
	var batch := SceneBatchLoader.new(PackedStringArray([STATION]))
	var taken: PackedScene = ResourceLoader.load_threaded_get(STATION)
	taken = null  # Nothing keeps it: the batch must ask again.
	await _finish(batch)
	assert_eq(batch.failed, PackedStringArray(), "not a failure")
	assert_true(batch.scenes[STATION] is PackedScene)


func test_a_broken_scene_fails_instead_of_retrying_forever() -> void:
	const BROKEN := "user://test_broken_scene.tscn"
	var file := FileAccess.open(BROKEN, FileAccess.WRITE)
	file.store_string("[gd_scene format=3]\n\n[node name=")
	file.close()
	var batch := SceneBatchLoader.new(PackedStringArray([BROKEN, SHIP]))
	await _finish(batch)
	DirAccess.remove_absolute(BROKEN)
	for error in get_errors():
		error.handled = true  # The engine reports the broken file.
	assert_true(batch.is_done())
	assert_eq(batch.failed, PackedStringArray([BROKEN]))
	assert_true(batch.scenes[SHIP] is PackedScene, "the rest still load")


func test_one_scene_loads_at_a_time() -> void:
	# Loading several at once deadlocked the engine: one thread compiled a script
	# that preloads, holding the script lock while it waited on a load, and
	# others' scenes waited for that lock. The server then never finished booting.
	var paths := PackedStringArray([SHIP, SYSTEM, "res://ships/earth alliance/hyperion/hyperion.tscn"])
	var batch := SceneBatchLoader.new(paths)
	var most := 0
	var frames := 0
	while not batch.is_done() and frames < 600:
		var in_flight := 0
		for path in paths:
			if not batch.scenes.has(path) \
					and ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				in_flight += 1
		most = maxi(most, in_flight)
		batch.poll()
		await get_tree().process_frame
		frames += 1
	assert_eq(most, 1)
	assert_eq(batch.scenes.size(), 3)
