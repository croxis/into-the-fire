extends GutTest
## The loading screen's load_scenes: batches run one after another, each
## handed to whoever asked for it.

const SHIP := "res://ships/Ship.tscn"
const SYSTEM := "res://systems/system_template.tscn"


func test_a_second_load_waits_for_the_first_and_each_gets_its_own() -> void:
	# A game left while its world loads, and another hosted at once.
	var loading: Control = preload("res://ui/loadingscreen/loading.tscn").instantiate()
	add_child_autofree(loading)
	var got := []
	loading.load_scenes(PackedStringArray([SHIP]), func(batch: SceneBatchLoader) -> void:
			got.append(batch.scenes.keys()))
	for i in 600:  # Until it has started (the ship preload comes first).
		if loading._batch:
			break
		await get_tree().process_frame
	loading.load_scenes(PackedStringArray([SYSTEM]), func(batch: SceneBatchLoader) -> void:
			got.append(batch.scenes.keys()))
	for i in 600:
		if got.size() == 2:
			break
		await get_tree().process_frame
	assert_eq(got, [[SHIP], [SYSTEM]])
	assert_false(loading.visible, "hidden once both are in")
