extends GutTest
## Production (economy slice 4, #32): a station runs a recipe X4 style. A
## cycle starts only when every input is in stock and its outputs will fit,
## takes its inputs then, and gives its outputs after its cycle time; a hold
## with no room for them stalls it. Goods and recipes here are test ones in
## their own registry, so content tuning can't break these tests.

const DIR := "user://test_production/"

var registry: ContentRegistry


func before_all() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	registry = ContentRegistry.new()
	for spec: Array in [["ice", 1.0], ["food", 2.0]]:
		var good := Good.new()
		good.display_name = spec[0]
		good.volume_m3 = spec[1]
		_register(StringName("t:" + spec[0]), &"good", good)
	var cook := Recipe.new()
	cook.display_name = "Cook"
	cook.inputs = {&"t:ice": 3}
	cook.outputs = {&"t:food": 2}
	cook.cycle_seconds = 100.0
	_register(&"t:cook", &"recipe", cook)
	var well := Recipe.new()  # A raw source: no inputs.
	well.display_name = "Well"
	well.outputs = {&"t:ice": 1}
	well.cycle_seconds = 20.0
	_register(&"t:well", &"recipe", well)


func after_all() -> void:
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + f)
	DirAccess.remove_absolute(DIR)


func _register(id: StringName, kind: StringName, resource: Resource) -> void:
	var path := DIR + String(id).replace(":", "_") + ".tres"
	ResourceSaver.save(resource, path)
	registry.register(id, kind, path)


func _station(capacity: float, recipe := &"t:cook") -> Production:
	var hold := CargoHold.new()
	hold.content = registry
	hold.capacity_m3 = capacity
	autofree(hold)
	var production := Production.new()
	production.content = registry
	production.hold = hold
	autofree(production)
	production.set_recipe(recipe)
	return production


func test_with_its_inputs_it_produces() -> void:
	var p := _station(100.0)
	p.hold.add(&"t:ice", 3)
	p.run(60.0)
	assert_eq(p.state(), Production.State.RUNNING)
	assert_eq(p.hold.units(&"t:ice"), 0, "inputs are taken as the cycle starts")
	assert_eq(p.hold.units(&"t:food"), 0, "not done yet")
	assert_eq(p.run(60.0), 1, "one cycle done")
	assert_eq(p.hold.units(&"t:food"), 2)
	assert_eq(p.state(), Production.State.WAITING_INPUTS)


func test_without_its_inputs_it_stalls() -> void:
	var p := _station(100.0)
	p.hold.add(&"t:ice", 2)  # One short.
	assert_eq(p.run(600.0), 0)
	assert_eq(p.state(), Production.State.WAITING_INPUTS)
	assert_eq(p.hold.units(&"t:ice"), 2, "nothing taken")
	assert_eq(p.elapsed, 0.0, "no time counts while it waits")


func test_time_left_over_runs_the_next_cycle() -> void:
	var p := _station(100.0)
	p.hold.add(&"t:ice", 9)
	assert_eq(p.run(250.0), 2)
	assert_eq(p.hold.units(&"t:food"), 4)
	assert_eq(p.hold.units(&"t:ice"), 0, "the third cycle started")
	assert_almost_eq(p.elapsed, 50.0, 0.001)


func test_a_raw_source_needs_no_inputs() -> void:
	var p := _station(100.0, &"t:well")
	assert_eq(p.run(60.0), 3)
	assert_eq(p.hold.units(&"t:ice"), 3)


func test_no_room_for_its_outputs_never_starts() -> void:
	# 3 ice out (3 m3), 2 food in (4 m3): 4 m3 of hold, 3 of them ice, has 1
	# free; 3 + 1 = 4 fits after the ice goes. A 3.5 m3 hold doesn't.
	var p := _station(3.5)
	p.hold.add(&"t:ice", 3)
	assert_eq(p.run(600.0), 0)
	assert_eq(p.state(), Production.State.HOLD_FULL)
	assert_eq(p.hold.units(&"t:ice"), 3, "inputs kept")
	var fits := _station(4.0)
	fits.hold.add(&"t:ice", 3)
	assert_eq(fits.run(100.0), 1, "the room its inputs leave counts")


func test_a_hold_filled_meanwhile_holds_the_finished_cycle() -> void:
	var p := _station(10.0, &"t:well")
	p.run(10.0)  # Half a cycle.
	p.hold.add(&"t:food", 5)  # A trader fills the hold: 10 m3.
	assert_eq(p.run(10.0), 0)
	assert_eq(p.state(), Production.State.HOLD_FULL)
	assert_true(p.running, "done, waiting for room")
	p.hold.remove(&"t:food", 1)  # A trader buys food: room for 2 ice.
	assert_eq(p.run(20.0), 2, "the cycle waiting at its end, then one more")
	assert_eq(p.hold.units(&"t:ice"), 2)


func test_no_recipe_is_idle() -> void:
	var p := _station(100.0, &"")
	assert_eq(p.run(600.0), 0)
	assert_eq(p.state(), Production.State.IDLE)


func test_an_unknown_recipe_is_idle_with_an_error() -> void:
	var p := _station(100.0, &"t:ice")  # A good, not a recipe.
	assert_push_error_count(1)
	assert_eq(p.state(), Production.State.IDLE)


# Saves -------------------------------------------------------------------------

func test_progress_survives_a_save() -> void:
	var p := _station(100.0)
	p.hold.add(&"t:ice", 3)
	p.run(70.0)
	var saved := p.progress()
	assert_eq(saved, {"recipe": &"t:cook", "running": true, "elapsed": 70.0})
	var back := _station(100.0, &"")
	back.restore(saved)
	back.set_recipe(&"t:cook")  # The scenario sets its recipe after the records.
	assert_eq(back.run(30.0), 1, "inputs already taken: it finishes")
	assert_eq(back.hold.units(&"t:food"), 2)


func test_a_new_recipe_starts_afresh() -> void:
	var p := _station(100.0, &"")
	p.restore({"recipe": &"t:cook", "running": true, "elapsed": 70.0})
	p.set_recipe(&"t:well")  # The scenario changed it since the save.
	assert_false(p.running)
	assert_eq(p.elapsed, 0.0)


func test_a_recipe_naming_a_missing_good_is_refused() -> void:
	var broken := Recipe.new()
	broken.display_name = "Broken"
	broken.outputs = {&"t:gone": 1}
	_register(&"t:broken", &"recipe", broken)
	var p := _station(100.0, &"t:broken")
	assert_push_error_count(1)
	assert_eq(p.state(), Production.State.IDLE, "its outputs would vanish")
	registry._entries.erase(&"t:broken")
