extends GutTest
## SpaceObject components: found by type in scene order, and their state carried
## in SpaceObject.component_state (the spawn and on-change sync of the object).


class Counter extends SpaceObjectComponent:
	var count := 0

	func get_state() -> Variant:
		return count

	func apply_state(state: Variant) -> void:
		count = state


class Plain extends SpaceObjectComponent:
	pass


## An object with: Counter "A", a Node3D "Holder" holding Plain "B" and Counter "C".
func _object() -> SpaceObject:
	var o := SpaceObject.new()
	var a := Counter.new()
	a.name = "A"
	o.add_child(a)
	var holder := Node3D.new()
	holder.name = "Holder"
	o.add_child(holder)
	var b := Plain.new()
	b.name = "B"
	holder.add_child(b)
	var c := Counter.new()
	c.name = "C"
	holder.add_child(c)
	return o


func test_found_in_scene_order_at_any_depth() -> void:
	var o: SpaceObject = add_child_autofree(_object())
	assert_eq(o.components().map(func(c: Node) -> String: return c.name), ["A", "B", "C", "CargoHold"])  # Its own hold, after the scene's


func test_each_knows_its_object() -> void:
	var o: SpaceObject = add_child_autofree(_object())
	for c in o.components():
		assert_eq(c.object, o)


func test_get_component_finds_the_first_of_a_type() -> void:
	var o: SpaceObject = add_child_autofree(_object())
	assert_eq(o.get_component(Counter).name, "A")
	assert_eq(o.get_component(Plain).name, "B")
	assert_null(o.get_component(JumpDrive))


func test_state_lists_only_components_that_have_one() -> void:
	var o: SpaceObject = add_child_autofree(_object())
	o.get_node("A").count = 3
	o.get_node("Holder/C").count = 5
	assert_eq(o.component_state, {0: 3, 2: 5})


func test_state_arriving_with_the_spawn_applies_once_ready() -> void:
	var server: SpaceObject = add_child_autofree(_object())
	server.get_node("Holder/C").count = 7
	var client := _object()
	client.component_state = server.component_state  # Before _ready, as a spawn sets it.
	add_child_autofree(client)
	assert_eq(client.get_node("Holder/C").count, 7)


func test_state_changes_apply_at_once_when_ready() -> void:
	var o: SpaceObject = add_child_autofree(_object())
	o.component_state = {0: 9}
	assert_eq(o.get_node("A").count, 9)


func test_a_component_of_a_nested_object_belongs_to_that_one() -> void:
	var outer: SpaceObject = add_child_autofree(_object())
	var inner := _object()
	outer.add_child(inner)
	assert_eq(outer.components().size(), 4, "A, B, C and its hold")
	assert_eq(inner.get_node("A").object, inner)


func test_without_a_world_nobody_watches() -> void:
	var o: SpaceObject = add_child_autofree(_object())
	assert_eq(o.get_node("A").watchers(), [] as Array[int])


func test_ships_sync_component_state() -> void:
	var ship: Node = autofree(preload("res://ships/Ship.tscn").instantiate())
	var config: SceneReplicationConfig = ship.get_node("MultiplayerSynchronizer").replication_config
	var path := NodePath(".:component_state")
	assert_true(config.has_property(path))
	assert_true(config.property_get_spawn(path), "late joiners get it with the spawn")
	assert_eq(config.property_get_replication_mode(path), SceneReplicationConfig.REPLICATION_MODE_ON_CHANGE)
