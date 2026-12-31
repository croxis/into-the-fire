extends GutTest
## Io's trade station as the hub of trade (#73; owner, 2026-12-24): it deals in
## every good, the Earth Alliance puts money in its fund every 4 hours, and in the
## Sandbox goods move between it and the other moons as timed freight nobody sees.

const WATER := &"b5:water"
const HOUR := 3600 * 60  # Ticks.

var galaxy: Galaxy
var sol: System
var io: Ship
var europa: Ship
var store: SaveStore
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = 0
	_start(&"b5:sandbox")


func after_each() -> void:
	NetworkTime._tick = _saved_tick
	if store:
		store.close()
		store = null


func _start(scenario: StringName) -> void:
	galaxy = _new_galaxy()
	galaxy.scenario_id = scenario
	assert_true(galaxy.start_new_world())
	_find()


func _new_galaxy() -> Galaxy:
	var g: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(g)
	return g


func _find() -> void:
	sol = galaxy.zones.system_for_content(&"b5:sol_system")
	io = sol.get_node("ships/Io Trade Station")
	europa = sol.get_node("ships/Europa Trade Station")


func _market(station: Ship) -> Market:
	return station.get_component(Market) as Market


func _treasury() -> Account:
	return galaxy.state.economy.treasury(galaxy.factions.find_by_name("Earth Alliance"))


## What the Earth Alliance gives other factions an hour (test_stipends.gd).
func _stipends() -> int:
	var sum := 0
	for f in (load(Content.path_of(galaxy.scenario_id)) as Scenario).factions:
		sum += f.stipend
	return sum


## The minute of game time ending at [param tick] passes in Sol, for what runs on
## the zone's clock.
func _minute(tick: int) -> void:
	galaxy.economy_tick.slot_tick = tick
	galaxy.station_grants.run_zone(sol, 60.0)
	galaxy.timed_freight.run_zone(sol, 60.0)


## [param station] has [param units] of [param good], and no station has anything else.
func _only(station: Ship, good: StringName, units: int) -> void:
	for ship in sol.get_ships():
		if ship.is_station:
			for id in ship.cargo.goods():
				ship.cargo.remove(id, ship.cargo.units(id))
	station.cargo.add(good, units)


func _coming(station: Ship, good: StringName) -> int:
	return galaxy.timed_freight.coming(station, good)


# Every good --------------------------------------------------------------------

func test_io_deals_in_every_good_in_both_scenarios() -> void:
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		_start(id)
		for good in Content.registry.ids(&"good"):
			assert_true(_market(io).trades(good), "%s: %s" % [id, good])
			assert_true(good in [WATER, &"b5:foodstuffs", &"b5:luxury_foods"] or _market(io).buys_up_to(good) > 0,
					"%s: buys %s" % [id, good])
		assert_false(_market(europa).trades(&"b5:rare_ore"), "%s: only Io" % id)


func test_io_sells_on_a_good_it_neither_needs_nor_makes() -> void:
	io.cargo.add(&"b5:rare_ore", 5)
	assert_eq(_market(io).sells_up_to(&"b5:rare_ore"), 5)


# The Earth Alliance's money ----------------------------------------------------

func test_the_earth_alliance_starts_with_a_trillion() -> void:
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		_start(id)
		assert_eq(_treasury().balance, 1_000_000_000_000 - _stipends(), id)  # The first are paid at once.


func test_it_puts_money_in_ios_fund_every_4_hours() -> void:
	var grant := _market(io).grant_credits
	assert_gt(grant, 0)
	var fund := _market(io).fund()
	var had := fund.balance
	var treasury := _treasury().balance
	galaxy.station_grants.run_zone(sol, 60.0)
	for minute in range(1, 8 * 60 + 1):
		galaxy.economy_tick.slot_tick = minute * 3600
		galaxy.station_grants.run_zone(sol, 60.0)
		if minute == 239:
			assert_eq(fund.balance, had, "not before 4 hours")
		elif minute == 240:
			assert_eq(fund.balance, had + grant, "at 4 hours")
	assert_eq(fund.balance, had + 2 * grant, "and at 8")
	assert_eq(_treasury().balance, treasury - 2 * grant, "out of the treasury: not new money")


func test_an_emptying_treasury_gives_what_it_has() -> void:
	var ledger := galaxy.state.economy.ledger
	ledger.sink(_treasury(), _treasury().balance - 70, "test")
	var had := _market(io).fund().balance
	galaxy.economy_tick.slot_tick = 4 * HOUR
	galaxy.station_grants.run_zone(sol, 60.0)
	assert_eq(_market(io).fund().balance, had + 70)


func test_a_maker_of_a_good_buys_none_of_it() -> void:
	_only(io, WATER, 6000)
	galaxy.state.economy.ledger.mint(_market(europa).fund(), 1_000_000, "test")
	_minute(HOUR)
	assert_eq(_coming(europa, WATER), 0)


# Freight -------------------------------------------------------------------------

func test_europas_water_reaches_io_hours_after_it_is_paid_for() -> void:
	_only(europa, WATER, 1000)
	galaxy.state.economy.ledger.mint(_market(io).fund(), 1_000_000, "test")
	var paid_to := _market(europa).fund().balance
	_minute(HOUR)
	assert_eq(_coming(io, WATER), 500, "half of what Europa had")
	assert_eq(io.cargo.units(WATER), 0, "not there yet")
	assert_gt(_market(europa).fund().balance, paid_to, "Europa is paid as it leaves")
	_minute(HOUR + 3600)
	assert_eq(_coming(io, WATER), 500, "once an hour, not each minute")
	_minute(5 * HOUR - 3600)
	assert_eq(io.cargo.units(WATER), 0, "3 h 59 min: still on the way")
	_minute(5 * HOUR)
	assert_eq(io.cargo.units(WATER), 500, "4 hours later")


func test_what_players_sell_at_io_goes_on_to_the_moons_that_want_it() -> void:
	var food := &"b5:foodstuffs"
	_only(io, food, 1000)
	galaxy.state.economy.ledger.mint(_market(europa).fund(), 1_000_000, "test")
	_minute(HOUR)
	assert_gt(_coming(europa, food), 0)


func test_freight_never_goes_to_where_it_is_worth_no_more() -> void:
	var food := &"b5:foodstuffs"
	_only(io, food, 50)  # A tenth of its target: dear.
	europa.cargo.add(food, 1000)  # Half of its own.
	galaxy.state.economy.ledger.mint(_market(europa).fund(), 1_000_000, "test")
	_minute(HOUR)
	assert_eq(_coming(europa, food), 0)


func test_goods_on_the_way_count_so_the_target_is_not_passed() -> void:
	galaxy.state.economy.ledger.mint(_market(io).fund(), 1_000_000, "test")
	_only(europa, WATER, 5000)
	for hour in range(1, 4):
		_minute(hour * HOUR)
	assert_gt(_coming(io, WATER), 0)
	assert_lte(io.cargo.units(WATER) + _coming(io, WATER), _market(io).target(WATER))


func test_freight_leaves_ios_last_credits_for_traders() -> void:
	_only(europa, WATER, 5000)
	var fund := _market(io).fund()
	var kept := _market(io).kept_credits
	assert_gt(kept, 0)
	galaxy.state.economy.ledger.sink(fund, fund.balance - kept - 100, "test")
	assert_eq(fund.balance, kept + 100)
	_minute(HOUR)
	assert_gte(fund.balance, kept)
	assert_gt(_coming(io, WATER), 0, "but it spends what is over")


func test_the_testbox_has_none_as_its_shuttles_fly_there() -> void:
	_start(&"b5:testbox")
	_only(europa, WATER, 5000)
	_minute(HOUR)
	assert_eq(galaxy.state.freight.size(), 0)


func test_freight_on_the_way_survives_a_save() -> void:
	_only(europa, WATER, 1000)
	galaxy.state.economy.ledger.mint(_market(io).fund(), 1_000_000, "test")
	_minute(HOUR)
	var units := _coming(io, WATER)
	assert_gt(units, 0)
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, 2 * HOUR), OK)
	var next := _new_galaxy()
	assert_true(next.continue_world(WorldSave.load_from(store)))
	galaxy = next
	_find()
	assert_eq(_coming(io, WATER), units)
	assert_almost_eq(galaxy.state.freight[0].due_tick, 5 * HOUR, 1, "due when it was")


func test_a_save_from_before_freight_goes_on_with_none() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, HOUR), OK)
	assert_eq(store.transaction([["DROP TABLE freight"], store.version_statement(17)]), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_true(store.has_table("freight"))
	assert_eq(WorldSave.load_from(store).freight.size(), 0)


func test_a_saved_world_gets_the_earth_alliances_money_once() -> void:
	var ledger := galaxy.state.economy.ledger
	ledger.sink(_treasury(), _treasury().balance, "as it was before")
	var id := &"b5:fund_earth_alliance"
	galaxy.state.migrations.erase(id)
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, HOUR), OK)
	galaxy = _new_galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	assert_eq(_treasury().balance, 1_000_000_000_000)
	assert_has(galaxy.state.migrations, id)


func test_testbox_europa_can_spare_water_for_babylon_5() -> void:
	# Shuttles between systems leave a seller half its target (CommanderCargo.leave_room),
	# and Europa's station can seldom afford to hold more than 4,000.
	_start(&"b5:testbox")
	assert_between(_market(europa).target(WATER), 2900, 3100)
	assert_eq(_market(europa).target(&"b5:foodstuffs"), 2000, "its other targets are as they were")
	assert_eq(_market(europa).target(&"b5:luxury_foods"), 800)


func test_freight_that_does_not_fit_waits() -> void:
	_only(europa, WATER, 1000)
	galaxy.state.economy.ledger.mint(_market(io).fund(), 1_000_000, "test")
	_minute(HOUR)
	var capacity := io.cargo.capacity_m3
	io.cargo.capacity_m3 = 200.0
	_minute(5 * HOUR)
	assert_eq(io.cargo.units(WATER), 200, "what fits")
	assert_eq(_due_at(io, WATER, 5 * HOUR), 300, "the rest is paid for, so it waits")
	io.cargo.capacity_m3 = capacity
	_minute(5 * HOUR + 3600)
	assert_eq(io.cargo.units(WATER), 500)


func test_freight_of_a_good_no_mod_has_is_kept() -> void:
	var l := TimedFreight.Load.new()
	l.to_id = io.ship_id
	l.good = &"gone:unobtainium"
	l.units = 5
	galaxy.state.freight.append(l)
	_minute(HOUR / 2)
	assert_has(galaxy.state.freight, l)
	assert_eq(l.units, 5)


## Units of [param good] for [param station] that were due by [param tick].
func _due_at(station: Ship, good: StringName, tick: int) -> int:
	var out := 0
	for l in galaxy.state.freight:
		if l.to_id == station.ship_id and l.good == good and l.due_tick <= tick:
			out += l.units
	return out


func test_the_economy_tick_runs_both() -> void:
	var tick := galaxy.economy_tick
	var treasury := _treasury().balance
	tick.advance_to(1)
	for minute in range(1, 4 * 60 + 2):
		tick.advance_to(minute * 3600)
		if minute == 61:
			assert_gt(galaxy.state.freight.size(), 0, "freight has left after an hour")
	assert_eq(_treasury().balance, treasury - _market(io).grant_credits - 4 * _stipends(),
			"one grant in 4 hours, and the stipends of each")


# Room for players --------------------------------------------------------------------

func test_proximas_shuttles_fill_io_to_a_quarter_with_parts() -> void:
	var parts := &"b5:machined_parts"
	var proxima: Ship = galaxy.zones.system_for_content(&"b5:proxima").get_node("ships/Proxima Station")
	galaxy.state.economy.ledger.mint(_market(io).fund(), 1_000_000, "test")
	proxima.cargo.add(parts, 1000)
	io.cargo.set_target(parts, 1000)
	galaxy.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5").cargo.add(parts, 1000)  # Wants none.
	_only(io, parts, 50)
	var run := CommanderCargo.best_run(galaxy, proxima, CargoRun.free_pilot(galaxy, proxima))
	assert_eq(run.get("good"), parts)
	assert_eq(run.get("units"), 200, "up to a quarter of Io's 1,000")
	io.cargo.add(parts, 200)
	assert_ne(CommanderCargo.best_run(galaxy, proxima, CargoRun.free_pilot(galaxy, proxima)).get("good"), parts, "and no more")
