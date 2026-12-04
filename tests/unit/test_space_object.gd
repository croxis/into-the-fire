extends GutTest
## SpaceObject: what every object in space has (a ship, a station, a jump gate),
## working on a bare object with no flight, crew or weapons.

var registry: FactionRegistry


func before_each() -> void:
	registry = FactionRegistry.new()


func _object() -> SpaceObject:
	var o := SpaceObject.new()
	o.faction_registry = registry
	o.max_health = 50
	add_child_autofree(o)
	return o


func test_a_ship_is_a_space_object() -> void:
	var ship: Node = autofree(preload("res://ships/Ship.tscn").instantiate())
	assert_true(ship is SpaceObject)


func test_starts_at_full_health() -> void:
	assert_eq(_object().health, 50)


func test_joins_and_leaves_its_factions_owned_list() -> void:
	var b5 := registry.create("Babylon 5")
	var o := _object()
	o.faction_id = b5.faction_id
	assert_has(b5.owned_ships, o)
	o.faction_id = FactionRegistry.NO_FACTION
	assert_does_not_have(b5.owned_ships, o)


func test_destroyed_once_at_zero_health() -> void:
	var b5 := registry.create("Babylon 5")
	var o := _object()
	o.faction_id = b5.faction_id
	watch_signals(o)
	o.take_shot(30.0, null)
	assert_signal_not_emitted(o, "destroyed")
	o.take_shot(30.0, null)
	o.take_shot(30.0, null)
	assert_signal_emit_count(o, "destroyed", 1)
	assert_does_not_have(b5.owned_ships, o, "a destroyed object leaves its faction")


func test_gives_off_its_base_emissions() -> void:
	var o := SpaceObject.new()
	o.em_output_base = 3.0
	add_child_autofree(o)
	assert_eq(o.em_output, 3.0)
	assert_eq(o.gravimetric_output, 0.0, "nothing to thrust with")


func test_without_parts_it_has_no_system_health() -> void:
	assert_eq(_object().system_healths.size(), 0)
