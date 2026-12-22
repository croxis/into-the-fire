extends GutTest
## What a scenario starts the economy with (economy slice 3, #31): players'
## money, faction treasuries and spending rules, stations' markets and funds.
## Money comes into a world once: a continued one keeps what it had.

var galaxy: Galaxy
var scenario: Scenario


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	scenario = Scenario.new()
	scenario.starting_money = 500
	var ea := ScenarioFaction.new()
	ea.name = "Earth Alliance"
	ea.accept_players = true
	ea.starting_money = 9000
	ea.spend_min_rank = 0
	ea.spend_allowance = 100
	ea.spend_approval_over = 40
	scenario.factions = [ea]
	scenario.systems = [&"b5:sol_system"]
	var station := ScenarioShip.new()
	station.content_id = &"b5:ea_trade_station"
	station.ship_name = "Shop"
	station.system = &"b5:sol_system"
	station.faction = "Earth Alliance"
	station.rails_body = &"io_station"
	station.market_targets = {&"b5:water": 100}
	station.market_stock = {&"b5:water": 40}
	station.operating_funds = 3000
	scenario.ships = [station]


func _build() -> void:
	assert_true(WorldBuilder.new(galaxy).start_scenario(scenario, WorldBuilder.load_now))


func _shop() -> Ship:
	return galaxy.zones.systems()[0].get_node("ships/Shop")


func _market() -> Market:
	return _shop().get_component(Market) as Market


func test_a_stations_market_opens_as_the_scenario_says() -> void:
	_build()
	assert_eq(_market().hold.target(&"b5:water"), 100)
	assert_eq(_market().hold.units(&"b5:water"), 40)
	assert_eq(_market().fund().balance, 3000)


func test_a_planets_station_trades_for_its_people() -> void:
	var io := BodyEconomy.new()
	io.body_id = &"io"
	io.civilian_population = 10_000
	scenario.bodies = [io]
	scenario.ships[0].economy_body = &"io"
	_build()
	assert_not_null(_market().planet, "its stock follows Io's people")
	assert_eq(_market().planet.body, io)
	assert_eq(_market().planet.fund, _market().fund())
	assert_gt(_market().hold.target(&"b5:foodstuffs"), 0, "Io wants food")
	assert_eq(_market().hold.target(&"b5:water"), 100, "the scenario's water target, larger than Io's")


func test_a_station_without_a_planet_has_none() -> void:
	_build()
	assert_null(_market().planet)


func test_a_faction_starts_with_money_and_who_may_spend_it() -> void:
	_build()
	var ea := galaxy.factions.find_by_name("Earth Alliance")
	assert_eq(galaxy.state.economy.treasury(ea).balance, 9000)
	var member := _shop().spawn_crew(Character.pilot_data("Member", ea.faction_id, 0, galaxy.ids.next_pilot()))
	assert_eq(galaxy.state.economy.budget_left(member), 40)


func test_a_player_gets_starting_money_once() -> void:
	_build()
	var ea := galaxy.factions.find_by_name("Earth Alliance")
	var economy := galaxy.state.economy
	var first := galaxy.spawns.enter_world(_shop(), "Trader", ea, 0, 7)
	assert_eq(economy.wallet_of(first).balance, 500)
	economy.ledger.transfer(economy.wallet_of(first), _market().fund(), 500, "test")
	var again := galaxy.spawns.enter_world(_shop(), "Trader", ea, 0, 7)
	assert_eq(economy.wallet_of(again).balance, 0, "spent is spent: a new life brings no more")


func test_a_continued_world_gets_no_new_money() -> void:
	_build()
	var ledger := galaxy.state.economy.ledger
	ledger.transfer(_market().fund(), galaxy.state.economy.ledger.account(Account.Owner.PLAYER, 1), 3000, "test")
	var ea := galaxy.factions.find_by_name("Earth Alliance")
	galaxy.state.economy.set_spending_rules(ea, 0, 10, 10)
	var member := _shop().spawn_crew(Character.pilot_data("Member", ea.faction_id, 0, galaxy.ids.next_pilot()))
	var before := ledger.entries().size()
	var builder := WorldBuilder.new(galaxy)
	builder._scenario = scenario
	builder._set_up_economy([_shop()])
	assert_eq(ledger.entries().size(), before, "nothing minted")
	assert_eq(_market().fund().balance, 0)
	assert_eq(galaxy.state.economy.budget_left(member), 10, "nor its old spending rules")


func test_a_scenario_edited_since_the_save_opens_no_wrong_market() -> void:
	# Another ship listed before the station: its place, and so its ID, moved.
	_build()
	var other := ScenarioShip.new()
	other.content_id = &"b5:babylon_5"
	other.market_targets = {&"b5:luxury_foods": 5}
	scenario.ships.push_front(other)
	var builder := WorldBuilder.new(galaxy)
	builder._scenario = scenario
	builder._set_up_economy([_shop()])
	assert_eq(_market().hold.target(&"b5:luxury_foods"), 0, "Babylon 5's, not the shop's")


func test_a_scenario_with_a_broken_market_is_refused() -> void:
	scenario.ships[0].market_targets = {&"b5:unobtainium": 5}
	scenario.ships[0].market_stock = {&"b5:hyperion": 5}
	scenario.starting_money = -1
	scenario.factions[0].spend_allowance = -5
	var errors := "; ".join(ScenarioLoader.validate(scenario, Content.registry))
	assert_string_contains(errors, "b5:unobtainium")
	assert_string_contains(errors, "b5:hyperion")
	assert_string_contains(errors, "starting money")
	assert_string_contains(errors, "spending")


func test_a_scenario_whose_station_makes_a_non_recipe_is_refused() -> void:
	scenario.ships[0].production_recipes = [&"b5:make_foodstuffs", &"b5:water"]
	var errors := ScenarioLoader.validate(scenario, Content.registry)
	assert_eq(errors.size(), 1)
	assert_string_contains("; ".join(errors), "'b5:water', which is not a recipe")


func test_the_games_scenarios_are_sound() -> void:
	for id in [&"b5:sandbox", &"b5:testbox"]:
		var s := load(Content.path_of(id)) as Scenario
		assert_eq(ScenarioLoader.validate(s, Content.registry), PackedStringArray(), id)
		assert_gt(s.starting_money, 0, id)
		assert_true(s.ships.any(func(e: ScenarioShip) -> bool: return not e.market_targets.is_empty()), id)
