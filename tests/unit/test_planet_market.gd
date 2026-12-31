extends GutTest
## A planet's orbital trade station (economy slice 5, #33): once an hour what the
## body's population makes over its needs appears in its stock, up to its target, and
## what it lacks goes from it. No money changes hands (owner, 2026-12-30;
## test_jovian_chain.gd checks it in a world). Goods are test ones.

const DIR := "user://test_planet_market/"

var registry: ContentRegistry


func before_all() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	registry = ContentRegistry.new()
	var water := Good.new()
	water.display_name = "Water"
	water.min_price = 5
	water.base_price = 10
	water.max_price = 20
	water.need_per_capita_hour = 0.002
	water.output_per_capita_hour = 0.01
	water.resource_tag = &"water_ice"
	_register(&"t:water", water)
	var food := Good.new()
	food.display_name = "Food"
	food.min_price = 10
	food.base_price = 20
	food.max_price = 40
	food.need_per_capita_hour = 0.06  # A thousand people eat one a minute.
	_register(&"t:food", food)
	var ore := Good.new()  # Nobody needs or makes it.
	ore.display_name = "Ore"
	_register(&"t:ore", ore)


func after_all() -> void:
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + f)
	DirAccess.remove_absolute(DIR)


func _register(id: StringName, good: Good) -> void:
	var path := DIR + String(id).replace(":", "_") + ".tres"
	ResourceSaver.save(good, path)
	registry.register(id, &"good", path)


func _body(population: int, tags: Array[StringName] = []) -> BodyEconomy:
	var b := BodyEconomy.new()
	b.body_id = &"test_moon"
	b.civilian_population = population
	b.resource_tags = tags
	return b


func _station(body: BodyEconomy, targets: Dictionary[StringName, int] = {},
		stock: Dictionary[StringName, int] = {}) -> PlanetMarket:
	var hold := CargoHold.new()
	hold.content = registry
	hold.capacity_m3 = 1_000_000.0
	autofree(hold)
	var market := Market.new()
	market.content = registry
	market.hold = hold
	autofree(market)
	market.open(targets, stock)
	var planet := PlanetMarket.new(body, market)
	planet.open()
	return planet


func test_what_a_colony_makes_arrives_in_hourly_batches() -> void:
	var europa := _station(_body(200_000, [&"water_ice"]))
	var hold := europa.market.hold
	var target := hold.target(&"t:water")
	assert_gt(target, 0, "it trades water")
	europa.run_batch()
	assert_eq(hold.units(&"t:water"), floori(europa.body.net_per_hour(registry.good(&"t:water"))),
			"an hour of its net supply at once")
	for i in 10:
		europa.run_batch()
	assert_eq(hold.units(&"t:water"), target, "full to its target, and no further")


func test_what_a_colony_uses_leaves_in_hourly_batches() -> void:
	var colony := _station(_body(1_000), {}, {&"t:food": 100})
	var hold := colony.market.hold
	assert_gt(hold.target(&"t:food"), 0, "it wants food")
	assert_eq(hold.target(&"t:water"), 4 * 2, "and a little water: 2 an hour for 4 hours")
	colony.run_batch()
	assert_eq(hold.units(&"t:food"), 40, "a thousand people eat 60 an hour")
	colony.run_batch()
	assert_eq(hold.units(&"t:food"), 0, "what there is: it waits for a trader")
	assert_eq(colony.market.price(&"t:food"), 40, "at its highest price")
	hold.add(&"t:food", 100)
	colony.run_batch()
	assert_eq(hold.units(&"t:food"), 40, "an hour's, not what it went without")


func test_a_part_of_a_unit_waits_for_the_next_batch() -> void:
	var colony := _station(_body(250), {}, {&"t:water": 10})  # Half a unit an hour.
	colony.run_batch()
	assert_eq(colony.market.hold.units(&"t:water"), 10)
	colony.run_batch()
	assert_eq(colony.market.hold.units(&"t:water"), 9, "one unit in two hours")


func test_its_target_is_the_larger_of_the_scenarios_and_the_planets() -> void:
	var europa := _station(_body(200_000, [&"water_ice"]), {&"t:water": 999_999, &"t:food": 1})
	assert_eq(europa.market.hold.target(&"t:water"), 999_999, "the scenario's, larger")
	assert_eq(europa.market.hold.target(&"t:food"), europa.body.target(registry.good(&"t:food")),
			"the planet's, larger")


func test_goods_nobody_needs_or_makes_are_left_alone() -> void:
	var colony := _station(_body(1_000), {&"t:ore": 50}, {&"t:ore": 20})
	colony.run_batch()
	assert_eq(colony.market.hold.units(&"t:ore"), 20)
	assert_eq(colony.market.hold.target(&"t:ore"), 50, "still traded at the scenario's target")


func test_an_unmodelled_good_is_left_alone() -> void:
	var body := _body(250_000)
	body.unmodelled = [&"t:food"]
	var b5 := _station(body, {}, {&"t:food": 100})
	assert_eq(b5.market.hold.target(&"t:food"), 0, "Babylon 5 doesn't want food")
	b5.run_batch()
	assert_eq(b5.market.hold.units(&"t:food"), 100)
