extends GutTest
## Life support (economy slice 6b, #34): crews of capital ships and stations use
## food and water from their own hold; out of either, they are short of supplies.

const WATER := &"b5:water"
const FOOD := &"b5:foodstuffs"

var galaxy: Galaxy
var system: System
var support: LifeSupport
var now := 0.0  # Game seconds.


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = Content.instantiate(&"b5:sol_system") as System
	galaxy.zones.add_system(system)
	support = LifeSupport.new()
	support.clock = func() -> float: return now
	now = 0.0


func _place(id: StringName) -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	if ship.is_station:
		system.add_station(ship)
	else:
		system.add_ship(ship)
	return ship


## Runs [param hours] of game time a minute at a time, as the economy tick does.
func _run_hours(hours: float) -> void:
	for i in roundi(hours * 60.0):
		now += 60.0
		support.run_zone(system, 60.0)


func test_a_capital_ship_needs_food_and_water_for_its_full_complement() -> void:
	var needs := LifeSupport.needs_of(_place(&"b5:hyperion"))
	assert_almost_eq(needs[WATER], 2.5, 0.001, "1,000 crew, 0.25 an hour per 100")
	assert_almost_eq(needs[FOOD], 1.25, 0.001)
	assert_eq(needs.size(), 2, "nothing else")


func test_small_craft_are_exempt() -> void:
	assert_eq(LifeSupport.needs_of(_place(&"b5:ea_shuttle_cargo")), {} as Dictionary[StringName, float])
	assert_eq(LifeSupport.short_of(_place(&"b5:aurora_starfury")), [] as Array[StringName])


func test_it_comes_out_of_its_own_hold() -> void:
	var ship := _place(&"b5:hyperion")
	ship.cargo.add(WATER, 100)
	ship.cargo.add(FOOD, 100)
	_run_hours(4.0)
	assert_eq(ship.cargo.units(WATER), 90)
	assert_eq(ship.cargo.units(FOOD), 95)


func test_a_small_crew_uses_whole_units_in_time_whatever_happens_between() -> void:
	# 20 crew: a unit of water in 20 hours. Each minute's part of a unit isn't
	# kept anywhere, so a new LifeSupport (a restart) must not lose any.
	var ship := _place(&"b5:ea_freighter_medium")
	ship.cargo.add(WATER, 10)
	for i in 4:
		_run_hours(10.0)
		support = LifeSupport.new()
		support.clock = func() -> float: return now
	assert_eq(ship.cargo.units(WATER), 8)


func test_out_of_a_good_it_is_short_until_restocked() -> void:
	var ship := _place(&"b5:hyperion")
	ship.cargo.add(WATER, 5)
	ship.cargo.add(FOOD, 50)
	assert_eq(LifeSupport.short_of(ship), [] as Array[StringName])
	_run_hours(2.0)
	assert_eq(LifeSupport.short_of(ship), [WATER] as Array[StringName])
	assert_eq(LifeSupport.work_rate(ship), 0.5)
	_run_hours(1.0)
	ship.cargo.add(WATER, 5)
	assert_eq(ship.cargo.units(WATER), 5, "no debt builds up")
	assert_eq(LifeSupport.work_rate(ship), 1.0)


func test_a_new_world_starts_it_supplied() -> void:
	var ship := _place(&"b5:hyperion")
	support.provision(ship)
	assert_eq(ship.cargo.units(WATER), 60, "a day's worth of play")
	assert_eq(ship.cargo.target(WATER), 60)
	support.provision(ship)
	assert_eq(ship.cargo.units(WATER), 60, "once")


func test_a_saved_hold_and_a_scenarios_stock_are_left_alone() -> void:
	var saved := _place(&"b5:hyperion")
	saved.cargo.restore({WATER: 0} as Dictionary[StringName, int])
	support.provision(saved)
	assert_eq(saved.cargo.units(WATER), 0, "it ran out before the save")
	var station := _place(&"b5:ea_trade_station")
	station.cargo.set_target(WATER, 900)
	station.cargo.add(WATER, 7)
	support.provision(station)
	assert_eq(station.cargo.units(WATER), 7)
	assert_eq(station.cargo.target(WATER), 900)


func test_an_empty_ship_saves_that_it_is_empty() -> void:
	# Its zone transfers and saves keep no targets; without one, an empty hold
	# would look like one no save had known, and be filled again on load.
	var ship := _place(&"b5:hyperion")
	_run_hours(1.0 / 60.0)
	assert_eq(ship.cargo.contents(), {WATER: 0, FOOD: 0} as Dictionary[StringName, int])


func test_civilians_count_once() -> void:
	var station := _place(&"b5:ea_trade_station")  # 5,000 crew.
	assert_almost_eq(LifeSupport.needs_of(station)[WATER], 12.5, 0.001)
	station.civilian_population = 1000
	assert_almost_eq(LifeSupport.needs_of(station)[WATER], 14.5, 0.001, "nobody else feeds them")
	var market := station.get_component(Market) as Market
	var body := BodyEconomy.new()
	body.unmodelled = [FOOD]
	var fed := body.with_people(station.civilian_population)
	assert_eq([body.civilian_population, fed.civilian_population], [0, 1000], "a copy: the scenario's is shared")
	market.planet = PlanetMarket.new(fed, market, galaxy.state.economy.ledger, market.fund())
	var needs := LifeSupport.needs_of(station)
	assert_almost_eq(needs[WATER], 12.5, 0.001, "its planet market feeds them")
	assert_false(needs.has(FOOD), "it grows its own")


func test_an_arena_has_no_life_support() -> void:
	var ship := _place(&"b5:hyperion")
	galaxy.spawns.rules = galaxy.spawns.rules.duplicate()
	galaxy.spawns.rules.unlimited_craft = true
	assert_true(LifeSupport.needs_of(ship).is_empty())


func test_babylon_5s_people_are_civilians() -> void:
	var b5 := _place(&"b5:babylon_5")
	assert_eq(b5.civilian_population, 250_000)
	assert_lt(b5.get_node("Crew").max_crew, 10_000, "its crew only")


func test_a_short_stations_production_runs_at_half_speed() -> void:
	var station := _place(&"b5:ea_trade_station")
	var module := station.get_components(Production)[0] as Production
	module.set_recipe(&"b5:make_luxury_foods")  # 600 s a cycle.
	station.cargo.add(WATER, 1000)
	station.cargo.add(FOOD, 1000)
	assert_eq(_minute_of_work(module), 60.0)
	station.cargo.remove(FOOD, 1000)
	assert_eq(_minute_of_work(module), 30.0)


## Game seconds [param module] gets on in one economy minute.
func _minute_of_work(module: Production) -> float:
	var before := module.elapsed
	galaxy.economy_tick._run_zone(system, 60.0)
	return module.elapsed - before


func test_those_aboard_are_told() -> void:
	var ship := _place(&"b5:hyperion")
	var ea := galaxy.factions.create("Earth Alliance", true)
	ship.faction_id = ea.faction_id
	var me := ship.spawn_crew(Character.pilot_data("Pilot", ea.faction_id, 0, galaxy.ids.next_pilot()))
	me._player_pilot_id = 1
	ship.cargo.add(WATER, 5)
	var told := galaxy.purse.purse_of(me)
	assert_eq(told.short_of, [FOOD])
	galaxy.purse.receive(told)
	assert_eq(SupplyLabel.text_for(galaxy.purse.short_of), "Short of supplies: no Foodstuffs aboard")
	assert_eq(SupplyLabel.text_for([]), "")


func test_late_economy_runs_charge_each_minute_once() -> void:
	# A run comes a few frames after its slot, by varying amounts: measured from
	# when it ran, minutes would overlap or leave gaps.
	var ship := _place(&"b5:hyperion")
	ship.cargo.add(WATER, 100)
	ship.cargo.add(FOOD, 100)
	var minute := 60 * NetworkTime.tickrate
	galaxy.economy_tick.advance_to(1)
	for i in range(1, 241):
		galaxy.economy_tick.advance_to(i * minute + (i * 37) % 200)
	assert_eq(ship.cargo.units(WATER), 90, "4 hours at 2.5")
	assert_eq(ship.cargo.units(FOOD), 95)


func test_a_save_from_before_life_support_gets_the_goods_it_never_knew() -> void:
	var ship := _place(&"b5:ea_freighter_medium")
	ship.cargo.restore({&"b5:luxury_foods": 9, WATER: 0} as Dictionary[StringName, int])
	support.provision(ship)
	assert_eq(ship.cargo.units(WATER), 0, "it had run out")
	assert_eq(ship.cargo.units(FOOD), 1, "the save says nothing of food: a day's worth")


func test_babylon_5_starts_with_a_day_of_water_and_still_buys_it() -> void:
	# Owner, 2026-12-22. Its people and crew share the stock. Its target must be
	# well over it, or it would buy none, at the lowest price, until it ran down.
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
		add_child_autofree(world)
		world.scenario_id = id
		assert_true(world.start_new_world())
		var b5: Ship = world.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5")
		var market := b5.get_component(Market) as Market
		var water := Content.registry.good(WATER)
		var per_hour: float = LifeSupport.needs_of(b5)[WATER] - market.planet.body.net_per_hour(water)
		assert_gte(b5.cargo.units(WATER) / per_hour, 24.0, "%s: hours of water" % id)
		assert_gte(market.buys_up_to(WATER), 10_000, "%s: buys more" % id)
		assert_gt(water.price_at(market.stock(WATER), market.target(WATER)), 18,
				"%s: over what Europa asks in a new world, so hauling it pays" % id)
