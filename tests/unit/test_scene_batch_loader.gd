extends GutTest
## SceneBatchLoader: several scenes loaded over several frames, one at a time,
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


func test_scripts_are_not_compiled_in_worker_pool_tasks() -> void:
	# In a pool task the engine gives each preload a task of its own. When another
	# worker took it first, that one waited for the script lock held by the
	# thread waiting for it, and 1 to 2 in 85 servers never finished booting.
	const OUTER := "res://tests/unit/fixtures/scene_loading/preloading_scene.tscn"
	const PROBE := "res://tests/unit/fixtures/scene_loading/thread_probe.gd"
	assert_false(ResourceLoader.has_cached(PROBE), "not compiled before this test")
	var batch := SceneBatchLoader.new(PackedStringArray([OUTER]))
	await _finish(batch)
	assert_true(batch.scenes[OUTER] is PackedScene)
	assert_false(load(PROBE).compiled_in_pool)


func test_one_scene_loads_each_poll() -> void:
	# The loading screen polls once a frame, so it is drawn between scenes.
	var batch := SceneBatchLoader.new(PackedStringArray([SHIP, SYSTEM]))
	assert_eq(batch.scenes.size(), 0)
	assert_eq(batch.poll(), 0.5)
	assert_false(batch.is_done())
	assert_eq(batch.poll(), 1.0)
	assert_true(batch.is_done())
