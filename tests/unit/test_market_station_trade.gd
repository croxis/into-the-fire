extends GutTest
## NPC freighters, slice 1 (#63): a station trades for itself at another station,
## with the hold of its own shuttle kept in that station's hangar. The trading
## station's operating fund pays and earns (its pilot's wallet is empty), and at
## home its goods only change holds. Goods and money are never made or lost.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"

var galaxy: Galaxy
var system: System
var ea: Faction
var home: Ship
var other: Ship
var record: ObjectRecord


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	home = _station("Home", Vector3.ZERO, 1000, 1000)
	other = _station("Other", Vector3(0, 0, 50000), 1000, 200)
	var shuttle: Ship = Content.instantiate(SHUTTLE)
	shuttle.ship_id = galaxy.ids.next_ship()
	system.add_ship(shuttle)
	shuttle.faction_id = ea.faction_id
	assert_true(DockingPolicy.bring_aboard(other, shuttle), "docked at the other station")
	record = (other.get_component(ShipStorage) as ShipStorage).stored().back()


func _station(station_name: String, at: Vector3, target: int, stock: int) -> Ship:
	var s: Ship = Content.instantiate(&"b5:ea_trade_station")
	s.ship_id = galaxy.ids.next_ship()
	s.name = station_name
	system.add_station(s)
	s.place(Transform3D(Basis(), at))
	s.faction_id = ea.faction_id
	_market(s).open({WATER: target} as Dictionary[StringName, int], {WATER: stock} as Dictionary[StringName, int])
	galaxy.state.economy.ledger.mint(_market(s).fund(), 100_000, "test")
	return s


func _market(s: Ship) -> Market:
	return s.get_component(Market) as Market


func _aboard() -> int:
	return record.cargo.units.get(WATER, 0) if record.cargo else 0


func _water() -> int:
	return _aboard() + _market(home).stock(WATER) + _market(other).stock(WATER)


func _money() -> int:
	return _market(home).fund().balance + _market(other).fund().balance


func test_a_station_buys_with_its_own_fund() -> void:
	var price := _market(other).quote_buy(WATER, 50)
	assert_eq(_market(other).trade_for(home, record, WATER, 50, false), "")
	assert_eq(_aboard(), 50)
	assert_eq(_market(home).fund().balance, 100_000 - price)
	assert_eq(_market(other).fund().balance, 100_000 + price)
	assert_eq(_water(), 1200)


func test_a_station_sells_into_its_own_fund() -> void:
	record.cargo = ObjectRecord.Cargo.new()
	record.cargo.units[WATER] = 80
	var price := _market(other).quote_sell(WATER, 80)
	assert_eq(_market(other).trade_for(home, record, WATER, 80, true), "")
	assert_eq(_aboard(), 0)
	assert_eq(_market(home).fund().balance, 100_000 + price)
	assert_eq(_market(other).fund().balance, 100_000 - price)


func test_a_refused_trade_moves_nothing() -> void:
	assert_eq(_market(other).trade_for(home, record, WATER, 201, false), "only 200 in stock")
	assert_eq(_market(other).trade_for(home, record, WATER, 1, true), "not that many aboard")
	var fund := _market(home).fund()
	galaxy.state.economy.ledger.sink(fund, fund.balance, "test")
	assert_string_contains(_market(other).trade_for(home, record, WATER, 10, false), "can't pay")
	assert_eq(_aboard(), 0)
	assert_eq(_water(), 1200)
	assert_eq(_money(), 100_000)


func test_a_hostile_station_is_refused() -> void:
	var raiders := galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(raiders, ea, -30)
	home.faction_id = raiders.faction_id
	assert_eq(_market(other).trade_for(home, record, WATER, 10, false), "hostile ships don't trade here")


func test_at_home_goods_change_holds_and_no_money_moves() -> void:
	assert_eq(_market(home).move_own(record, WATER, 300, false), 300)
	assert_eq(_aboard(), 300)
	assert_eq(_market(home).stock(WATER), 700)
	assert_eq(_market(home).move_own(record, WATER, 1000, true), 300, "all it has")
	assert_eq(_aboard(), 0)
	assert_eq(_water(), 1200)
	assert_eq(_money(), 200_000)


func test_loading_at_home_stops_at_a_full_hold() -> void:
	record.cargo = ObjectRecord.Cargo.new()
	record.cargo.units[WATER] = 900  # The shuttle takes 1000 m3.
	assert_eq(_market(home).move_own(record, WATER, 500, false), 100)
	assert_eq(_aboard(), 1000)


func test_how_many_to_buy_keeps_to_the_price_and_the_money() -> void:
	var m := _market(other)
	assert_eq(m.count_to_buy(record, WATER, 50, 0, 1_000_000), 50, "no limit")
	assert_eq(m.count_to_buy(record, WATER, 5000, 0, 1_000_000), 200, "all it has")
	assert_eq(m.count_to_buy(record, WATER, 50, m.price(WATER) - 1, 1_000_000), 0, "too dear now")
	var budget := m.quote_buy(WATER, 20)
	assert_eq(m.count_to_buy(record, WATER, 50, 0, budget), 20, "what the money covers")
	m.hold.remove(WATER, 200)
	assert_eq(m.count_to_buy(record, WATER, 50, 0, 1_000_000), 0, "sold out")


func test_how_many_to_sell_keeps_to_the_price_and_the_buyers_money() -> void:
	record.cargo = ObjectRecord.Cargo.new()
	record.cargo.units[WATER] = 900
	var m := _market(other)
	assert_eq(m.count_to_sell(record, WATER, 0, CargoPayers.payer_with(_market(home).fund())), 800, "what the station wants")
	assert_eq(m.count_to_sell(record, WATER, m.price(WATER) + 1, CargoPayers.payer_with(_market(home).fund())), 0, "too cheap now")
	var fund := m.fund()
	galaxy.state.economy.ledger.sink(fund, fund.balance - m.quote_sell(WATER, 30), "test")
	assert_eq(m.count_to_sell(record, WATER, 0, CargoPayers.payer_with(_market(home).fund())), 30, "what it can pay for")


func test_a_goods_contract_pays_the_station_that_delivers() -> void:
	record.cargo = ObjectRecord.Cargo.new()
	record.cargo.units[WATER] = 40
	var treasury := galaxy.state.economy.treasury(ea)
	galaxy.state.economy.ledger.mint(treasury, 1000, "test")
	assert_not_null(galaxy.state.objectives.post_delivery(0, ea.faction_id, other.ship_id, WATER, 40, 5, treasury,
			"Water", 0))
	var price := _market(other).quote_sell(WATER, 40)
	assert_eq(_market(other).trade_for(home, record, WATER, 40, true), "")
	assert_eq(_market(home).fund().balance, 100_000 + price + 200)
