extends GutTest
## The first production chain (economy slice 5, #33), traded end to end in the
## Testbox: Europa's water -> Ganymede (its people farm: foodstuffs by the
## population formula, owner 2026-12-21; it buys water too) -> Callisto
## makes luxury foods from foodstuffs and water -> Babylon 5 buys luxury foods
## and water. One player flies EAS Tradewind between Sol's trade stations;
## the haul through hyperspace to Ran is skipped (its cargo is moved to a
## second freighter docked at Babylon 5).

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var sol: System
var ship: Ship
var pilot: Character


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())
	sol = galaxy.zones.system_for_content(&"b5:sol_system")
	ship = sol.get_node("ships/EAS Tradewind")
	var io: Ship = sol.get_node("ships/Io Trade Station")
	pilot = galaxy.spawns.enter_world(ship, "Trader", io.faction, 1, 7)
	assert_eq((ship.get_node("Consoles/Helm") as Console).take(pilot), "")
	galaxy.state.economy.ledger.mint(galaxy.state.economy.wallet_of(pilot), 100_000, "test money")


func after_each() -> void:
	NetworkTime._tick = 0


func _station(station_name: String) -> Ship:
	return sol.get_node("ships/" + station_name)


func _market(station: Ship) -> Market:
	return station.get_component(Market) as Market


## Docks the freighter at [param station] straight away: flying there is tested
## elsewhere (test_freighter_trade.gd).
func _dock_at(station: Ship) -> void:
	var dock: CapitalDock = DockingPolicy.capital_docks_of(station)[0]
	var at := dock.global_basis.orthonormalized()
	var facing := Basis(at.y, PI) * at
	var port := ship.global_transform.affine_inverse() * ship.docking.global_position
	ship.place(Transform3D(facing, dock.global_position - facing * port))
	ship.docking.dock_at(dock, NetworkTime.tick)
	assert_eq(Market.open_to(pilot), _market(station), "docked at %s" % station.name)


func _buy(station: Ship, good: StringName, count: int) -> void:
	var m := _market(station)
	assert_eq(m.trade(pilot, good, count, false, m.quote_buy(good, count)), "", "bought %s at %s" % [good, station.name])


func _sell(station: Ship, good: StringName, count: int) -> void:
	var m := _market(station)
	assert_eq(m.trade(pilot, good, count, true, m.quote_sell(good, count)), "", "sold %s at %s" % [good, station.name])


## [param minutes] of economy time pass in every zone.
func _minutes(minutes: int) -> void:
	var tick := galaxy.economy_tick
	var period := 60 * NetworkTime.tickrate
	var start := NetworkTime.tick + 1
	tick.advance_to(start)
	for step in range(1, minutes * 4 + 1):
		tick.advance_to(start + step * period / 4)


func _empty(station: Ship) -> void:
	for id in station.cargo.goods():
		station.cargo.remove(id, station.cargo.units(id))


func test_the_chain_trades_end_to_end() -> void:
	var europa := _station("Europa Trade Station")
	var ganymede := _station("Ganymede Trade Station")
	var callisto := _station("Callisto Trade Station")
	_empty(ganymede)  # Each step has only what it makes or the trader brings.
	_empty(callisto)

	_dock_at(europa)
	var water_cost := _market(europa).quote_buy(&"b5:water", 400) / 400.0
	_buy(europa, &"b5:water", 400)

	_dock_at(ganymede)
	_sell(ganymede, &"b5:water", 200)
	_minutes(61)  # Its hourly batch.
	var food := ganymede.cargo.units(&"b5:foodstuffs")
	assert_gte(food, 45, "Ganymede's farmers grew foodstuffs")
	assert_lt(ganymede.cargo.units(&"b5:water"), 200, "and its people drank the water")
	_buy(ganymede, &"b5:foodstuffs", 45)

	_dock_at(callisto)
	_sell(callisto, &"b5:foodstuffs", 45)  # Its people and crew eat some.
	_sell(callisto, &"b5:water", 30)
	_minutes(20)
	var luxury := callisto.cargo.units(&"b5:luxury_foods")
	assert_gte(luxury, 14, "Callisto made luxury foods from them")
	_buy(callisto, &"b5:luxury_foods", luxury)

	# Through the Io gate and hyperspace to Ran: the haul is not this test's.
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var b5: Ship = ran.get_node("ships/Babylon 5")
	var hauler: Ship = Content.instantiate(&"b5:ea_freighter_medium")
	hauler.ship_id = galaxy.ids.next_ship()
	ran.add_ship(hauler)
	hauler.faction_id = ship.faction_id
	for id in ship.cargo.goods():
		for lot in ship.cargo.take(id, ship.cargo.units(id)):
			hauler.cargo.put(lot)
	ship = hauler
	pilot = galaxy.spawns.enter_world(hauler, "Trader", ship.faction, 1, 7)
	assert_eq((hauler.get_node("Consoles/Helm") as Console).take(pilot), "")
	var dock: CapitalDock = DockingPolicy.capital_docks_of(b5)[0]
	hauler.docking.dock_at(dock, NetworkTime.tick)
	assert_eq(Market.open_to(pilot), _market(b5), "docked at Babylon 5")

	var wallet: Account = galaxy.state.economy.wallet_of(pilot)
	var before := wallet.balance
	var water := hauler.cargo.units(&"b5:water")  # The crew drank a little.
	var water_price := _market(b5).quote_sell(&"b5:water", water) / float(water)
	_sell(b5, &"b5:luxury_foods", luxury)
	_sell(b5, &"b5:water", water)
	assert_gt(wallet.balance, before, "Babylon 5 paid")
	assert_gt(water_price, water_cost, "water is worth more at Babylon 5 than at Europa")


func test_the_colonies_move_goods_but_no_money() -> void:
	# Owner, 2026-12-30: a trade station stands for its colony. Only traders and freight pay.
	var europa := _station("Europa Trade Station")
	var ganymede := _station("Ganymede Trade Station")
	_empty(europa)
	ganymede.cargo.add(&"b5:water", 1_000)
	var water := ganymede.cargo.units(&"b5:water")
	var funds := {}
	for s: Ship in [europa, ganymede]:
		funds[s] = _market(s).fund().balance
	_minutes(61)
	assert_gt(europa.cargo.units(&"b5:water"), 1_000, "an hour of Europa's water came up")
	assert_lt(ganymede.cargo.units(&"b5:water"), water - 500, "and Ganymede's people took theirs")
	for s: Ship in funds:
		assert_eq(_market(s).fund().balance, funds[s], "%s neither paid nor was paid" % s.name)


func test_sols_moons_ride_rails_and_their_stations_trade_for_them() -> void:
	var bodies := sol.ephemeris.system
	for moon in [&"io", &"europa", &"ganymede", &"callisto"]:
		assert_not_null(bodies.find(moon), "%s is on rails" % moon)
	for moon in ["Europa", "Ganymede", "Callisto"]:
		var station := _station("%s Trade Station" % moon)
		assert_not_null(_market(station).planet, "%s's station trades for its people" % moon)
		assert_eq(_market(station).planet.body.body_id, StringName(moon.to_lower()))
	assert_true(_market(_station("Europa Trade Station")).trades(&"b5:water"))
	assert_eq(_station("Io Trade Station").get_component(Production).recipe_id, &"b5:make_common_ore",
			"ore (owner, 2026-12-25), no food: Ganymede makes that")
	assert_null(_station("Ganymede Trade Station").get_component(Production).recipe, "its food is its people's")
	assert_eq(_station("Callisto Trade Station").get_component(Production).recipe_id, &"b5:make_luxury_foods")
	var b5: Ship = galaxy.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5")
	assert_eq(_market(b5).planet.body.civilian_population, 250_000)
	assert_false(_market(b5).trades(&"b5:foodstuffs"), "its food is net zero")


func test_testbox_parks_the_moon_stations_by_the_gate_and_the_sandbox_puts_them_at_their_moons() -> void:
	var ephemeris := Ephemeris.new(load("res://systems/sol/sol.tres") as CelestialSystem)
	var gate := ephemeris.position_of(&"jump_gate", 0.0)
	for id in ["testbox", "sandbox"]:
		var scenario: Scenario = load("res://content/scenarios/%s.tres" % id)
		for moon: StringName in [&"europa", &"ganymede", &"callisto"]:
			var entry: ScenarioShip = scenario.ships.filter(func(e: ScenarioShip) -> bool:
				return e.economy_body == moon)[0]
			var at := ephemeris.position_of(entry.rails_body, 0.0)
			if id == "testbox":  # Minutes apart for testing (owner, 2026-12-21).
				assert_lt(at.distance_to(gate), 100_000.0, "%s: %s by the gate" % [id, moon])
			else:  # Real distances (owner, 2026-12-21): hours from the gate at sublight.
				var from_moon := at.distance_to(ephemeris.position_of(moon, 0.0))
				assert_lt(from_moon, 5_000_000.0, "%s: %s's station orbits it" % [id, moon])
				assert_gt(at.distance_to(gate), 100_000_000.0, "%s: %s is far from the gate" % [id, moon])
