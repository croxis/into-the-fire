extends GutTest
## CargoHold (economy slice 2, #30): one shared pool in m^3 on a ship or
## station, whole units of goods, nothing added past capacity. Goods here are
## test goods in their own registry, so content tuning can't break these tests.

const GOODS_DIR := "user://test_cargo_goods/"

var registry: ContentRegistry
var _peer: ENetMultiplayerPeer
var _client_root: Node


func before_all() -> void:
	DirAccess.make_dir_recursive_absolute(GOODS_DIR)
	registry = ContentRegistry.new()
	for spec: Array in [["crate", 1.0], ["half", 0.5], ["tenth", 0.1], ["big", 3.0]]:
		var good := Good.new()
		good.display_name = spec[0]
		good.volume_m3 = spec[1]
		var path: String = GOODS_DIR + spec[0] + ".tres"
		ResourceSaver.save(good, path)
		registry.register(StringName("t:" + spec[0]), &"good", path)
	registry.register(&"t:not_a_good", &"recipe", "res://content/recipes/make_foodstuffs.tres")


func after_all() -> void:
	for f in DirAccess.get_files_at(GOODS_DIR):
		DirAccess.remove_absolute(GOODS_DIR + f)
	DirAccess.remove_absolute(GOODS_DIR)


func after_each() -> void:
	if _peer:
		get_tree().set_multiplayer(null, _client_root.get_path())
		_peer.close()
		_peer = null


func _hold(capacity: float) -> CargoHold:
	var hold := CargoHold.new()
	hold.capacity_m3 = capacity
	hold.content = registry
	return add_child_autofree(hold)


func test_adds_and_counts_whole_units() -> void:
	var hold := _hold(10.0)
	assert_eq(hold.add(&"t:crate", 4), 4)
	assert_eq(hold.add(&"t:crate", 2), 2)
	assert_eq(hold.units(&"t:crate"), 6)
	assert_eq(hold.units(&"t:half"), 0, "a good it doesn't hold")
	assert_almost_eq(hold.used_m3(), 6.0, 0.0001)
	assert_almost_eq(hold.free_m3(), 4.0, 0.0001)


func test_adding_stops_at_capacity() -> void:
	var hold := _hold(10.0)
	assert_eq(hold.add(&"t:crate", 15), 10, "only what fits goes in")
	assert_eq(hold.units(&"t:crate"), 10)
	assert_eq(hold.add(&"t:crate", 1), 0, "full")
	assert_almost_eq(hold.free_m3(), 0.0, 0.0001)


func test_one_pool_shared_by_every_good() -> void:
	var hold := _hold(10.0)
	hold.add(&"t:crate", 6)
	assert_eq(hold.units_that_fit(&"t:half"), 8)
	assert_eq(hold.units_that_fit(&"t:big"), 1)
	assert_eq(hold.add(&"t:half", 20), 8)
	assert_eq(hold.add(&"t:big", 1), 0, "no room left for anything")


func test_a_unit_never_goes_in_partly() -> void:
	var hold := _hold(5.0)
	assert_eq(hold.add(&"t:big", 2), 1, "3 m3 a unit: the second needs 6 m3 in all")
	assert_almost_eq(hold.free_m3(), 2.0, 0.0001)


func test_small_volumes_fill_exactly() -> void:
	# 0.1 is not exact in floating point: ten of them must still fit in 1 m3.
	var hold := _hold(1.0)
	assert_eq(hold.add(&"t:tenth", 10), 10)
	assert_eq(hold.add(&"t:tenth", 1), 0)
	var big := _hold(1000.0)
	for i in 100:
		big.add(&"t:tenth", 100)
	assert_eq(big.units(&"t:tenth"), 10000, "no drift after many adds")


func test_removes_up_to_what_it_holds() -> void:
	var hold := _hold(10.0)
	hold.add(&"t:crate", 5)
	hold.add(&"t:half", 2)
	assert_eq(hold.remove(&"t:crate", 3), 3)
	assert_eq(hold.units(&"t:crate"), 2)
	assert_eq(hold.remove(&"t:crate", 9), 2, "only what is there")
	assert_eq(hold.units(&"t:crate"), 0)
	assert_eq(hold.remove(&"t:big", 1), 0, "none held")
	assert_eq(hold.goods(), [&"t:half"] as Array[StringName], "an emptied good leaves the list")
	assert_almost_eq(hold.free_m3(), 9.0, 0.0001)


func test_goods_are_listed_in_id_order() -> void:
	var hold := _hold(100.0)
	hold.add(&"t:tenth", 1)
	hold.add(&"t:crate", 1)
	assert_eq(hold.goods(), [&"t:crate", &"t:tenth"] as Array[StringName])


func test_bad_requests_change_nothing() -> void:
	var hold := _hold(10.0)
	assert_eq(hold.add(&"t:missing", 1), 0, "unknown ID")
	assert_eq(hold.add(&"t:not_a_good", 1), 0, "not a good")
	assert_eq(hold.add(&"t:crate", 0), 0, "nothing to add")
	assert_eq(hold.add(&"t:crate", -3), 0, "negative units would be a remove")
	assert_eq(hold.remove(&"t:crate", -3), 0, "negative units would be an add")
	assert_push_error_count(4, "unknown, wrong kind, and the two negatives")
	assert_eq(hold.goods(), [] as Array[StringName])


func test_target_stock_per_good() -> void:
	# Slice 3 prices by stock against a target (X4 linear pricing).
	var hold := _hold(10.0)
	assert_eq(hold.target(&"t:crate"), 0, "none set")
	hold.set_target(&"t:crate", 40)
	assert_eq(hold.target(&"t:crate"), 40, "a target may exceed capacity: it is a wish")
	hold.set_target(&"t:crate", 0)
	assert_eq(hold.target(&"t:crate"), 0)
	assert_eq(hold.targets(), {}, "a target of 0 is no target")
	hold.set_target(&"t:crate", -1)
	assert_push_error_count(1)
	assert_eq(hold.target(&"t:crate"), 0)


func test_found_as_a_component_of_its_object() -> void:
	var object := SpaceObject.new()
	var hold := CargoHold.new()
	hold.content = registry
	object.add_child(hold)
	add_child_autofree(object)
	assert_eq(object.get_component(CargoHold), hold)
	assert_eq(hold.object, object)


func test_uses_the_game_content_by_default() -> void:
	var hold := CargoHold.new()
	hold.capacity_m3 = 2.0
	add_child_autofree(hold)
	assert_eq(hold.add(&"b5:water", 1), 1)


func test_only_the_server_changes_cargo() -> void:
	var hold := _hold(10.0)
	hold.add(&"t:crate", 2)
	_client_root = hold
	var client := SceneMultiplayer.new()
	_peer = ENetMultiplayerPeer.new()
	_peer.create_client("127.0.0.1", 9)  # Never connects: a client all the same.
	client.multiplayer_peer = _peer
	get_tree().set_multiplayer(client, hold.get_path())
	assert_eq(hold.add(&"t:crate", 1), 0)
	assert_eq(hold.remove(&"t:crate", 1), 0)
	hold.set_target(&"t:crate", 5)
	assert_push_error_count(3)
	assert_eq(hold.units(&"t:crate"), 2)
	assert_eq(hold.target(&"t:crate"), 0)


# Saves -------------------------------------------------------------------------

func test_contents_count_what_it_holds_and_what_it_wants_and_lacks() -> void:
	var hold := _hold(10.0)
	hold.set_target(&"t:crate", 5)
	hold.set_target(&"t:half", 5)
	hold.add(&"t:crate", 3)
	hold.add(&"t:big", 1)
	assert_eq(hold.contents(), {&"t:crate": 3, &"t:big": 1, &"t:half": 0} as Dictionary[StringName, int])


func test_restoring_brings_back_exactly_what_it_held() -> void:
	var hold := _hold(4.0)
	hold.add(&"t:half", 1)
	assert_false(hold.restored)
	hold.restore({&"t:crate": 6, &"t:big": 0, &"gone:spice": 2})
	assert_true(hold.restored)
	assert_eq(hold.units(&"t:crate"), 6, "all of it, though its hold was made smaller since")
	assert_eq(hold.free_m3(), 0.0)
	assert_eq(hold.goods(), [&"t:crate"] as Array[StringName], "in place of what it had")
	assert_eq(hold.contents(), {&"t:crate": 6, &"gone:spice": 2} as Dictionary[StringName, int],
			"with what no mod has, for the next save")


func test_a_negative_capacity_is_infinite() -> void:
	var hold := _hold(-1.0)
	assert_true(hold.is_infinite())
	assert_eq(hold.free_m3(), INF)
	assert_eq(hold.add(&"t:crate", 1000000), 1000000)


func test_a_bare_object_gets_an_empty_hold() -> void:
	var object := SpaceObject.new()
	add_child_autofree(object)
	assert_not_null(object.cargo)
	assert_eq(object.get_component(CargoHold), object.cargo)
	assert_false(object.cargo.exists(), "capacity 0: no hold")


## The capacity of each type's hold, live and stored in a hangar (StoredHold reads
## it from the scene file), whether set in its scene or inherited (0, no hold).
const CAPACITIES := {
	&"b5:aurora_starfury": 0.5,
	&"b5:ea_shuttle_cargo": 1000.0,
	&"b5:hyperion": 5000.0,
	&"b5:raider_carrier": 1000000.0,
	&"b5:ea_freighter_medium": 240000.0,
	&"b5:ea_trade_station": 5000000.0,
	&"b5:babylon_5": 10000000.0,
	&"b5:raider_fighter": 5.0,
	&"b5:sentri": 2.0,
	&"b5:jump_gate": 0.0,
	&"b5:jump_point": 0.0,
	&"b5:nav_beacon": 0.0,
	&"b5:cargo_container": -1.0,
}


## A fighter's little hold (owner: the raider fighter's 5 m³) doesn't make it a ship for cargo runs.
func test_a_fighter_with_a_small_hold_is_no_cargo_ship() -> void:
	for id: StringName in [&"b5:aurora_starfury", &"b5:raider_fighter", &"b5:ea_shuttle_cargo"]:
		var record := ObjectRecord.new()
		record.content_id = id
		assert_eq(StoredHold.is_cargo_ship(record), id == &"b5:ea_shuttle_cargo", String(id))


func test_every_type_has_one_hold_node_sized_in_its_scene() -> void:
	for id: StringName in CAPACITIES:
		var object: SpaceObject = autofree(Content.instantiate(id))
		var holds := object.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n is CargoHold)
		assert_eq(holds.size(), 1, "%s: one hold, from its scene" % id)
		assert_eq(object.cargo, object.get_node_or_null("CargoHold"), "%s: the scene's" % id)
		assert_eq(object.cargo.capacity_m3, CAPACITIES[id], "%s: live" % id)


func test_a_stored_ship_has_the_hold_its_scene_gives_it() -> void:
	for id: StringName in CAPACITIES:
		var record := ObjectRecord.new()
		record.content_id = id
		assert_eq(StoredHold.capacity_of(record), CAPACITIES[id], "%s: stored" % id)
