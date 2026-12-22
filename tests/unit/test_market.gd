extends GutTest
## Station markets (economy slice 3, #31): X4 linear pricing by stock against a
## target, and what a station will buy and sell. Goods here are test goods in
## their own registry, so content tuning can't break these tests.

const GOODS_DIR := "user://test_market_goods/"

var registry: ContentRegistry


func before_all() -> void:
	DirAccess.make_dir_recursive_absolute(GOODS_DIR)
	registry = ContentRegistry.new()
	# name, m3 a unit, min, base, max price
	for spec: Array in [["crate", 1.0, 10, 20, 30], ["cheap", 1.0, 1, 2, 3], ["big", 5.0, 100, 150, 200]]:
		var good := Good.new()
		good.display_name = spec[0]
		good.volume_m3 = spec[1]
		good.min_price = spec[2]
		good.base_price = spec[3]
		good.max_price = spec[4]
		var path: String = GOODS_DIR + spec[0] + ".tres"
		ResourceSaver.save(good, path)
		registry.register(StringName("t:" + spec[0]), &"good", path)


func after_all() -> void:
	for f in DirAccess.get_files_at(GOODS_DIR):
		DirAccess.remove_absolute(GOODS_DIR + f)
	DirAccess.remove_absolute(GOODS_DIR)


func _good(id: StringName) -> Good:
	return registry.good(id)


# --- Pricing ---------------------------------------------------------------

func test_empty_sells_at_max_price() -> void:
	assert_eq(_good(&"t:crate").price_at(0, 100), 30)


func test_at_or_over_target_sells_at_min_price() -> void:
	assert_eq(_good(&"t:crate").price_at(100, 100), 10)
	assert_eq(_good(&"t:crate").price_at(250, 100), 10, "over target stays at min")


func test_price_runs_linearly_between() -> void:
	var crate := _good(&"t:crate")
	assert_eq(crate.price_at(50, 100), 20, "half full: halfway")
	assert_eq(crate.price_at(25, 100), 25)
	assert_eq(crate.price_at(75, 100), 15)


func test_price_is_a_whole_number() -> void:
	# 30 - 20 * 1/3 = 23.33...: rounded.
	assert_eq(_good(&"t:crate").price_at(1, 3), 23)
	assert_eq(_good(&"t:crate").price_at(2, 3), 17)


func test_price_is_never_below_one() -> void:
	var free := Good.new()
	free.min_price = 0  # A broken good: problems() names it, pricing still holds.
	free.max_price = 0
	assert_eq(free.price_at(5, 10), 1)


func test_no_target_prices_as_full() -> void:
	# A good a station wants none of: as if over target.
	assert_eq(_good(&"t:crate").price_at(0, 0), 10)


# --- What a station buys and sells ------------------------------------------

## A station (a bare SpaceObject) with a hold of [param capacity] m3 and a market.
func _station(capacity: float) -> Market:
	var station := SpaceObject.new()
	var hold := CargoHold.new()
	hold.capacity_m3 = capacity
	hold.content = registry
	station.add_child(hold)
	var market := Market.new()
	station.add_child(market)
	add_child_autofree(station)
	return market


func test_market_prices_its_own_stock() -> void:
	var market := _station(1000.0)
	market.hold.set_target(&"t:crate", 100)
	market.hold.add(&"t:crate", 50)
	assert_eq(market.price(&"t:crate"), 20)


func test_trades_only_goods_with_a_target() -> void:
	var market := _station(1000.0)
	market.hold.set_target(&"t:crate", 10)
	market.hold.add(&"t:big", 3)  # Held, but no target: not for sale.
	assert_true(market.trades(&"t:crate"))
	assert_false(market.trades(&"t:big"))
	assert_eq(market.sells_up_to(&"t:big"), 0)
	assert_eq(market.buys_up_to(&"t:big"), 0)
	assert_eq(market.goods(), [&"t:crate"] as Array[StringName])


func test_stops_buying_at_target() -> void:
	var market := _station(1000.0)
	market.hold.set_target(&"t:crate", 100)
	market.hold.add(&"t:crate", 70)
	assert_eq(market.buys_up_to(&"t:crate"), 30)
	market.hold.add(&"t:crate", 40)
	assert_eq(market.buys_up_to(&"t:crate"), 0, "over target: buys none")


func test_stops_buying_when_the_hold_is_full() -> void:
	var market := _station(20.0)
	market.hold.set_target(&"t:crate", 100)
	market.hold.set_target(&"t:big", 100)
	market.hold.add(&"t:crate", 12)
	assert_eq(market.buys_up_to(&"t:crate"), 8, "room for 8, below target")
	assert_eq(market.buys_up_to(&"t:big"), 1, "5 m3 each: one fits in 8 m3")


func test_sells_all_its_stock_of_a_traded_good() -> void:
	var market := _station(1000.0)
	market.hold.set_target(&"t:crate", 10)
	market.hold.add(&"t:crate", 25)
	assert_eq(market.sells_up_to(&"t:crate"), 25)


func test_a_quote_prices_each_unit_as_stock_moves() -> void:
	# Each unit at the stock it leaves or arrives at, so a big trade can't
	# take every unit at the first unit's price.
	var market := _station(1000.0)
	market.hold.set_target(&"t:crate", 4)
	market.hold.add(&"t:crate", 2)
	# Buying 2 from stock 2 of 4: units priced at stock 2 (20) then 1 (25).
	assert_eq(market.quote_buy(&"t:crate", 2), 45)
	# Selling 2 into stock 2 of 4: each at the stock it brings it to, 3 (15)
	# then 4 (10), so buying a unit and selling it back gains nothing.
	assert_eq(market.quote_sell(&"t:crate", 2), 25)


func test_buying_and_selling_back_gains_nothing() -> void:
	var market := _station(1000.0)
	market.hold.set_target(&"t:crate", 3)
	market.hold.add(&"t:crate", 2)
	var paid := market.quote_buy(&"t:crate", 1)
	market.hold.remove(&"t:crate", 1)
	assert_eq(market.quote_sell(&"t:crate", 1), paid)


func test_state_for_clients_lists_traded_goods() -> void:
	var market := _station(1000.0)
	market.hold.set_target(&"t:crate", 100)
	market.hold.add(&"t:crate", 50)
	market.hold.add(&"t:big", 1)
	var state: Dictionary = market.get_state()
	assert_eq(state.keys(), [&"t:crate"], "untraded goods stay private")
	assert_eq(state[&"t:crate"], [20, 50, 50, 100, 50], "price, stock, buys up to, target, sells up to")
