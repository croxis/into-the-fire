extends GutTest
## Planet supply and demand (economy slice 5, #33; owner, 2026-12-19): a
## body's static population sets what it needs and makes. Demand = population
## x per-capita need; supply = population x per-capita output, only for goods
## it has the resource tag for, times an efficiency rising with log(population).
## Goods here are test ones, so content tuning can't break these tests.

var water: Good
var food: Good


func before_each() -> void:
	water = Good.new()
	water.need_per_capita_hour = 0.002
	water.output_per_capita_hour = 0.01
	water.resource_tag = &"water_ice"
	food = Good.new()
	food.need_per_capita_hour = 0.001
	food.output_per_capita_hour = 0.0015
	food.resource_tag = &"farmland"


func _body(population: int, tags: Array[StringName] = []) -> BodyEconomy:
	var b := BodyEconomy.new()
	b.body_id = &"test_moon"
	b.civilian_population = population
	b.resource_tags = tags
	return b


func test_efficiency_rises_with_log_of_population() -> void:
	assert_almost_eq(_body(1_000).efficiency(), 0.5, 1e-9, "a thousand: half")
	assert_almost_eq(_body(1_000_000).efficiency(), 1.0, 1e-9, "a million: full")
	assert_gt(_body(1_000_000_000).efficiency(), 1.0, "a core world: more than full")
	assert_eq(_body(0).efficiency(), 0.0, "nobody: nothing")
	assert_eq(_body(1).efficiency(), 0.0)


func test_demand_is_population_times_need() -> void:
	assert_almost_eq(_body(250_000).demand_per_hour(water), 500.0, 1e-9)


func test_supply_needs_the_resource_tag() -> void:
	assert_eq(_body(200_000).supply_per_hour(water), 0.0, "no water ice: no water")
	var europa := _body(200_000, [&"water_ice"])
	assert_almost_eq(europa.supply_per_hour(water), 200_000 * 0.01 * europa.efficiency(), 1e-9)


func test_a_colony_imports_food_and_a_world_exports_it() -> void:
	assert_lt(_body(1_000, [&"farmland"]).net_per_hour(food), 0.0, "a thousand farmers still import")
	assert_gt(_body(1_000_000, [&"farmland"]).net_per_hour(food), 0.0, "a million export")


func test_an_unmodelled_good_is_neither_needed_nor_made() -> void:
	var b5 := _body(250_000, [&"farmland"])
	b5.unmodelled = [&"b5:foodstuffs"]
	assert_false(b5.models(&"b5:foodstuffs"), "Babylon 5's food is net zero")
	assert_true(b5.models(&"b5:water"))


func test_its_target_stock_is_hours_of_its_net_flow() -> void:
	var b := _body(250_000)
	b.stock_hours = 4.0
	assert_eq(b.target(water), 2000, "500 an hour for 4 hours")
	assert_eq(_body(0).target(water), 0, "nobody: no market")
