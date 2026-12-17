extends GutTest
## Faction tree queries.
##
## Each test gets its own FactionRegistry, so there is no shared state to reset.

var registry: FactionRegistry


func before_each() -> void:
	registry = FactionRegistry.new()


func _make(faction_name: String, parent: Faction = null) -> Faction:
	return registry.create(faction_name, true, false, parent)


func test_get_children_returns_only_direct_children() -> void:
	var b5 := _make("Babylon 5")
	var aircrew := _make("Aircrew", b5)
	var ops := _make("Ops", b5)
	_make("Night Shift", ops)  # A grandchild of b5.

	assert_eq(b5.get_children(), [aircrew, ops] as Array[Faction])
	assert_eq(_make("Lonely").get_children().size(), 0)


func test_is_a_parent_walks_up_the_tree() -> void:
	var ea := _make("Earth Alliance")
	var b5 := _make("Babylon 5", ea)
	var aircrew := _make("Aircrew", b5)

	assert_true(aircrew.is_a_parent(b5), "direct parent")
	assert_true(aircrew.is_a_parent(ea), "grandparent")
	assert_false(ea.is_a_parent(aircrew), "a child is not a parent")
	assert_false(ea.is_a_parent(b5), "top faction has no parents")


func test_get_faction_by_name() -> void:
	var b5 := _make("Babylon 5")
	assert_eq(registry.find_by_name("Babylon 5"), b5)


func test_add_member_moves_character_between_factions() -> void:
	var narn := _make("Narn Regime")
	var drazi := _make("Drazi Freehold")
	var pilot: Character = autofree(preload("res://characters/character.tscn").instantiate())
	pilot.pilot_id = 4
	pilot.faction_registry = registry

	narn.add_member(pilot)
	drazi.add_member(pilot)

	assert_eq(pilot.faction, drazi)
	assert_does_not_have(narn.member_ids, 4, "left the old faction")
	assert_eq(drazi.member_ids, [4] as Array[int])


func test_remove_member_leaves_no_faction() -> void:
	var narn := _make("Narn Regime")
	var pilot: Character = autofree(preload("res://characters/character.tscn").instantiate())
	pilot.faction_registry = registry
	narn.add_member(pilot)

	narn.remove_member(pilot)

	assert_eq(pilot.faction_id, FactionRegistry.NO_FACTION)
	assert_null(pilot.faction, "0 is no faction, not the first faction")
