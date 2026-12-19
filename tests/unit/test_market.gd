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
