extends GutTest
## A station's progress through a production cycle is saved (economy slice 4,
## #32): its inputs left the hold as the cycle started, so a cycle restarted on
## load would lose them. Sandbox's Callisto trade station makes luxury foods
## (Io's made foodstuffs until slice 5, #33).

const SHOP := "Callisto Trade Station"

var store: SaveStore
var _galaxies: Array[Galaxy] = []


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	NetworkTime._tick = 0


func after_each() -> void:
	for galaxy in _galaxies:
		if is_instance_valid(galaxy):
			galaxy.saver.store = null  # Freed after this: no save into a closed store.
	_galaxies.clear()
	store.close()
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _galaxy() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	_galaxies.append(galaxy)
	return galaxy


func _world() -> Galaxy:
	var galaxy := _galaxy()
	assert_true(galaxy.start_new_world())
	galaxy.saver.store = store
	return galaxy


func _continue() -> Galaxy:
	var galaxy := _galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	galaxy.saver.store = store
	return galaxy


func _stop(galaxy: Galaxy) -> void:
	assert_eq(store.flush(), OK)
	galaxy.saver.store = null
	remove_child(galaxy)
	galaxy.free()


func _production(galaxy: Galaxy) -> Production:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.name == SHOP:
				return ship.get_component(Production) as Production
	return null


func test_the_sandbox_callisto_station_makes_luxury_foods() -> void:
	var world := _galaxy()
	assert_true(world.start_new_world())  # Not saved.
	var p := _production(world)
	assert_not_null(p)
	assert_eq(p.recipe_id, &"b5:make_luxury_foods")
	var water := p.hold.units(&"b5:water")
	var luxury := p.hold.units(&"b5:luxury_foods")
	assert_eq(p.run(p.recipe.cycle_seconds), 1)
	assert_eq(p.hold.units(&"b5:water"), water - 2 * p.recipe.inputs[&"b5:water"], "the next cycle has started")
	assert_eq(p.hold.units(&"b5:luxury_foods"), luxury + p.recipe.outputs[&"b5:luxury_foods"])


func test_a_cycle_under_way_comes_back() -> void:
	var world := _world()
	var p := _production(world)
	p.run(100.0)
	var water := p.hold.units(&"b5:water")
	assert_eq(world.saver.save_now(), OK)
	_stop(world)

	var back := _production(_continue())
	assert_eq(back.progress(), {"recipe": &"b5:make_luxury_foods", "running": true, "elapsed": 100.0})
	assert_eq(back.hold.units(&"b5:water"), water, "its inputs not taken twice")


func test_an_unchanged_cycle_writes_no_row_again() -> void:
	var world := _world()
	_production(world).run(100.0)
	assert_eq(world.saver.save_now(), OK)
	var rows := world.saver.objects._written.values().map(
			func(t: Dictionary) -> Array: return t.get("object_production", []))
	assert_eq(rows.filter(func(r: Array) -> bool: return not r.is_empty()).size(), 3,
			"three stations make things: Callisto, Io (ore) and Proxima (parts)")
	_stop(world)


func test_a_save_from_before_production_starts_its_cycles_afresh() -> void:
	var world := _world()
	_production(world).run(100.0)
	assert_eq(world.saver.save_now(), OK)
	_stop(world)
	assert_eq(store.transaction([["DROP TABLE object_production"], store.version_statement(9)]), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)
	var back := _production(_continue())
	assert_eq(back.recipe_id, &"b5:make_luxury_foods", "from the scenario")
	assert_false(back.running, "no saved cycle")


func test_its_market_offers_change_only_when_its_stock_does() -> void:
	# Offers are component state: the synchronizer sends them only on change,
	# and only to clients that know the station (fog of war).
	var world := _galaxy()
	assert_true(world.start_new_world())
	var p := _production(world)
	p.hold.remove(&"b5:water", 1_000_000)  # Nothing to make luxury foods from.
	var stalled: Dictionary = p.object.component_state.duplicate(true)
	p.run(600.0)
	assert_eq(p.state(), Production.State.WAITING_INPUTS)
	assert_eq(p.object.component_state, stalled, "a stalled station sends nothing")
	p.hold.add(&"b5:water", 30)
	p.run(p.recipe.cycle_seconds)
	assert_ne(p.object.component_state, stalled, "new stock and prices to send")
