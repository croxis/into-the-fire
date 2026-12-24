extends GutTest
## What a new trader can do in the Sandbox (#73; owner, 2026-12-24): join the
## Earth Alliance or the Jovian Colonies, borrow a station's cargo shuttle with
## no rank and no money down, and find a load worth taking to the other end of
## the gate route. Babylon 5 makes Spoo out of nothing for now and Io buys it.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const SPOO := &"b5:spoo"

var galaxy: Galaxy
var io: Ship
var b5: Ship
var me: Character


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = &"b5:sandbox"
	assert_true(galaxy.start_new_world())
	io = galaxy.zones.system_for_content(&"b5:sol_system").get_node("ships/Io Trade Station")
	b5 = galaxy.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5")


## A new player of [param faction_name] starts aboard [param station], as the join menu asks.
func _join(faction_name: String, station: Ship) -> void:
	var players: Players = galaxy.get_node("Players")
	players.check_player("Newcomer", "pw", multiplayer.get_unique_id())
	var system_name := String(System.find_for(station).name)
	galaxy.spawns._request_spawn(galaxy.factions.find_by_name(faction_name).faction_id, system_name,
			String(station.name), "")
	me = galaxy.zones.player_character(players.get_node("Newcomer").player_id)
	assert_not_null(me, "%s may start at %s" % [faction_name, station.name])
	assert_eq(me.current_ship if me else null, station)


## The shuttles the ready room offers them.
func _shuttles(station: Ship) -> Array[Dictionary]:
	return ShipLaunch.choices_for(station, me, galaxy.ids).filter(func(row: Dictionary) -> bool:
		return StringName(row.content_id) == SHUTTLE)


func _market(station: Ship) -> Market:
	return station.get_component(Market) as Market


## The most units of [param good] that [param credits] buy there, no more than it sells.
func _affordable(market: Market, good: StringName, credits: int) -> int:
	var count := 0
	while count < market.sells_up_to(good) and market.quote_buy(good, count + 1) <= credits:
		count += 1
	return count


## They buy [param good] with all they have into a borrowed shuttle at
## [param station], and leave in it with the load aboard.
func _borrow_load_and_launch(station: Ship, good: StringName) -> void:
	var offered := _shuttles(station)
	assert_gt(offered.size(), 0, "a shuttle to borrow at %s" % station.name)
	if offered.is_empty():
		return
	var id: int = offered[0].id
	var market := _market(station)
	var wallet := galaxy.state.economy.wallet_of(me)
	assert_eq(wallet.balance, 1000, "starting money")
	var count := _affordable(market, good, wallet.balance)
	assert_gt(count, 0, "%s sells %s" % [station.name, good])
	if count == 0:
		return
	assert_eq(market.trade(me, good, count, false, market.quote_buy(good, count), false, id), "", "loaded")
	assert_eq(ShipLaunch.launch(station, me, galaxy.ids, id), "", "launched")
	me = galaxy.zones.player_character(galaxy.get_node("Players/Newcomer").player_id)
	assert_eq(me.current_ship.ship_id, id, "flying the shuttle they loaded")
	assert_eq(me.current_ship.cargo.units(good), count, "its load aboard")


func test_an_earth_alliance_trader_borrows_a_shuttle_at_babylon_5() -> void:
	_join("Earth Alliance", b5)
	_borrow_load_and_launch(b5, SPOO)


func test_an_earth_alliance_trader_borrows_a_shuttle_at_io() -> void:
	_join("Earth Alliance", io)
	_borrow_load_and_launch(io, &"b5:luxury_foods")


func test_a_jovian_trader_borrows_a_shuttle_at_io() -> void:
	_join("Jovian Colonies", io)
	_borrow_load_and_launch(io, &"b5:luxury_foods")


func test_a_first_load_of_spoo_pays_at_io() -> void:
	var made := _affordable(_market(b5), SPOO, 1000)
	assert_gt(made, 0)
	assert_lte(made, _market(io).buys_up_to(SPOO), "Io takes it all")
	var profit := _market(io).quote_sell(SPOO, made) - _market(b5).quote_buy(SPOO, made)
	assert_gte(profit, 250, "a first run with 1,000 credits is worth flying")


func test_babylon_5_makes_spoo_from_nothing() -> void:
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		var entry: ScenarioShip = (load(Content.path_of(id)) as Scenario).ships.filter(
				func(e: ScenarioShip) -> bool: return e.content_id == &"b5:babylon_5")[0]
		assert_eq(entry.production_recipes, [&"b5:make_spoo"] as Array[StringName], id)
	var recipe := Content.registry.recipe(&"b5:make_spoo")
	assert_not_null(recipe)
	if recipe == null:
		return
	assert_eq(recipe.inputs, {} as Dictionary[StringName, int])
	var before := b5.cargo.units(SPOO)
	(b5.get_component(Production) as Production).run(3600.0)
	assert_gt(b5.cargo.units(SPOO), before, "an hour makes some")
	assert_true(_market(b5).trades(SPOO), "and it sells it")


func test_babylon_5s_people_leave_the_spoo_for_traders() -> void:
	assert_false(_market(b5).planet.goods().has(SPOO), "what they eat isn't modelled")
	assert_true(_market(io).planet.goods().has(SPOO), "Io's people buy it: that pays for it, again and again")


func test_only_io_buys_spoo_for_now() -> void:
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		for body in (load(Content.path_of(id)) as Scenario).bodies:
			assert_eq(body.models(SPOO), body.body_id == &"io", "%s: %s" % [id, body.body_id])
