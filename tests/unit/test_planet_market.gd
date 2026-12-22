extends GutTest
## A planet's orbital trade station (economy slice 5, #33): on each economy
## tick its stock moves toward what the body's population implies. An exporter
## (supply over demand) fills toward its target, buying from the planet; an
## importer drains as its people buy. The planet is the money source: what it
## buys is new money into the station's fund (Ledger.mint), what it sells the
## station pays out of the world (Ledger.sink). Goods are test ones.

const DIR := "user://test_planet_market/"

var registry: ContentRegistry
var ledger: Ledger
var fund: Account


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


func before_each() -> void:
	ledger = Ledger.new()
	fund = ledger.account(Account.Owner.STATION, 1, Account.FUND_OPERATING)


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


func _station(body: BodyEconomy, money := 1_000_000, targets: Dictionary[StringName, int] = {},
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
	ledger.mint(fund, money, "test money")
	var planet := PlanetMarket.new(body, market, ledger, fund)
	planet.open()
	return planet


func test_europa_gains_water_toward_its_target() -> void:
	var europa := _station(_body(200_000, [&"water_ice"]))
	var hold := europa.market.hold
	var target := hold.target(&"t:water")
	assert_gt(target, 0, "it trades water")
	var net := europa.body.net_per_hour(registry.good(&"t:water"))
	europa.run(60.0)
	assert_eq(hold.units(&"t:water"), floori(net / 60.0), "a minute of its net supply")
	for i in 600:
		europa.run(60.0)
	assert_eq(hold.units(&"t:water"), target, "full to its target, and no further")


func test_the_station_pays_for_what_the_planet_sells_it() -> void:
	var europa := _station(_body(200_000, [&"water_ice"]))
	var before := fund.balance
	var coming := floori(europa.body.net_per_hour(registry.good(&"t:water")) / 60.0)
	var cost := europa.market.quote_sell(&"t:water", coming)
	europa.run(60.0)
	assert_eq(fund.balance, before - cost, "paid as a trader selling it would be: money leaves the world")


func test_a_station_with_no_money_buys_no_more_than_it_can_pay() -> void:
	var europa := _station(_body(200_000, [&"water_ice"]), 100)
	europa.run(600.0)
	assert_gt(europa.market.hold.units(&"t:water"), 0, "some")
	assert_lte(europa.market.hold.units(&"t:water"), 100 / 5, "no more than 100 credits buy")
	assert_gte(fund.balance, 0)


func test_a_small_colony_wants_food() -> void:
	var colony := _station(_body(1_000), 0, {}, {&"t:food": 10})
	var hold := colony.market.hold
	assert_gt(hold.target(&"t:food"), 0, "it wants food")
	assert_eq(hold.target(&"t:water"), 4 * 2, "and a little water: 2 an hour for 4 hours")
	colony.run(60.0)
	assert_eq(hold.units(&"t:food"), 9, "a thousand people eat one a minute")
	assert_eq(fund.balance, _food_price_at(colony, 10), "its people pay for what they eat: new money")
	for i in 20:
		colony.run(60.0)
	assert_eq(hold.units(&"t:food"), 0, "eaten up: it waits for a trader")
	assert_eq(colony.market.price(&"t:food"), 40, "at its highest price")


func _food_price_at(planet: PlanetMarket, stock: int) -> int:
	return registry.good(&"t:food").price_at(stock, planet.market.hold.target(&"t:food"))


func test_a_flow_under_a_unit_a_tick_still_arrives() -> void:
	var colony := _station(_body(500), 0, {}, {&"t:food": 10})  # Half a unit a minute.
	colony.run(60.0)
	colony.run(60.0)
	assert_eq(colony.market.hold.units(&"t:food"), 9, "one unit in two minutes")


func test_its_target_is_the_larger_of_the_scenarios_and_the_planets() -> void:
	var europa := _station(_body(200_000, [&"water_ice"]), 0, {&"t:water": 999_999, &"t:food": 1})
	assert_eq(europa.market.hold.target(&"t:water"), 999_999, "the scenario's, larger")
	assert_eq(europa.market.hold.target(&"t:food"), europa.body.target(registry.good(&"t:food")),
			"the planet's, larger")


func test_goods_nobody_needs_or_makes_are_left_alone() -> void:
	var colony := _station(_body(1_000), 0, {&"t:ore": 50}, {&"t:ore": 20})
	colony.run(600.0)
	assert_eq(colony.market.hold.units(&"t:ore"), 20)
	assert_eq(colony.market.hold.target(&"t:ore"), 50, "still traded at the scenario's target")


func test_an_unmodelled_good_is_left_alone() -> void:
	var body := _body(250_000)
	body.unmodelled = [&"t:food"]
	var b5 := _station(body, 0, {}, {&"t:food": 100})
	assert_eq(b5.market.hold.target(&"t:food"), 0, "Babylon 5 doesn't want food")
	b5.run(600.0)
	assert_eq(b5.market.hold.units(&"t:food"), 100)
