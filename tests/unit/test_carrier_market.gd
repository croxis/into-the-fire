extends GutTest
## The Raider carrier's market (#77; owner, 2026-12-25): Raiders sell it loot at
## a flat half of the normal price, from its one fund, and buy goods back at a
## small markup; every carrier trades, with its own side only.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const PARTS := &"b5:machined_parts"
const ORE := &"b5:common_ore"
const WATER := &"b5:water"
const PEER := 0  # Nobody connected: no RPC is sent.

var galaxy: Galaxy
var raiders: Faction
var carrier: Ship
var market: Market
var raider: Character
var store: SaveStore


func before_each() -> void:
	galaxy = _new_galaxy()
	galaxy.start_new_world()  # The Sandbox, the default.
	raiders = galaxy.factions.find_by_name("Raiders")
	carrier = _carriers(galaxy)[0]
	market = carrier.get_component(Market) as Market
	raider = _join(raiders, 7)


func after_each() -> void:
	if store:
		store.close()
		store = null
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _new_galaxy() -> Galaxy:
	var g: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(g)
	return g


func _carriers(g: Galaxy) -> Array[Ship]:
	var out: Array[Ship] = []
	for ship in g.zones.hyperspace().get_ships():
		if ship.faction and ship.faction.resource_name == "Raiders" and ship.is_capital and not ship.is_queued_for_deletion():
			out.append(ship)
	return out


func _join(side: Faction, player_id: int) -> Character:
	return carrier.spawn_crew(Character.pilot_data("Player %d" % player_id, side.faction_id, PEER,
			galaxy.ids.next_pilot(), player_id))


## A cargo shuttle of the Raiders' with [param cargo], docked: its ID.
func _dock_shuttle(cargo: Dictionary, at := carrier) -> int:
	var ship := Content.instantiate(SHUTTLE) as Ship
	ship.ship_id = galaxy.ids.next_ship()
	System.find_for(at).add_ship(ship)
	ship.faction_id = raiders.faction_id
	for id: StringName in cargo:
		# The raider's loot, at a cost that leaves no profit to share (test_cargo_shares).
		ship.cargo.put(CargoPayers.wallet_payer(raider).with(id, cargo[id], 1_000_000))
	assert_true(DockingPolicy.bring_aboard(at, ship), "docked")
	return ship.ship_id


func _units(good: StringName, ship_id: int) -> int:
	for hangar in ShipStorage.all_of(carrier):
		for r in hangar.stored():
			if r.object_id == ship_id:
				return r.cargo.units.get(good, 0) if r.cargo else 0
	return -1


func _money(who := raider) -> int:
	return galaxy.state.economy.wallet_of(who).balance


func _sell(good: StringName, count: int, ship_id: int, who := raider) -> String:
	return market.trade(who, good, count, true, 0, false, ship_id)


func _buy(good: StringName, count: int, ship_id: int, who := raider) -> String:
	return market.trade(who, good, count, false, 1_000_000, false, ship_id)


# Price -----------------------------------------------------------------------

func test_it_deals_in_every_good() -> void:
	for id in Content.registry.ids(&"good"):
		assert_true(market.trades(id), id)


func test_it_pays_half_the_normal_price_whatever_its_stock() -> void:
	for id in market.goods():
		var half := maxi(roundi(Content.registry.good(id).base_price * 0.5), 1)
		assert_eq(market.quote_sell(id, 10), 10 * half, id)
	market.hold.add(ORE, 900)
	assert_eq(market.quote_sell(ORE, 100), 2500)


func test_it_never_pays_more_than_any_station_asks() -> void:
	# Else buying at a station and selling here would make money from nothing.
	for id in market.goods():
		assert_true(market.quote_sell(id, 1) <= Content.registry.good(id).min_price, id)


func test_it_sells_for_a_little_more_than_it_pays() -> void:
	assert_eq(market.price(PARTS), 83, "75 and a tenth, rounded up")
	assert_eq(market.quote_buy(PARTS, 4), 332)
	for id in market.goods():
		assert_gt(market.quote_buy(id, 1), market.quote_sell(id, 1), "buying and selling back loses: %s" % id)
	assert_lt(market.price(PARTS), Content.registry.good(PARTS).min_price, "worth taking to a station")


func test_a_markup_too_small_to_see_is_still_a_credit() -> void:
	market.markup = 0.0
	assert_eq(market.quote_buy(WATER, 1), market.quote_sell(WATER, 1) + 1)


func test_a_station_still_prices_by_stock() -> void:
	var m := Market.new()
	autofree(m)
	assert_eq([m.pays_share, m.own_side_only], [0.0, false])


# Selling and buying ----------------------------------------------------------

func test_a_raider_sells_loot_from_a_docked_shuttle() -> void:
	var id := _dock_shuttle({PARTS: 100})
	var had := market.stock(PARTS)
	var money := _money()
	assert_eq(_sell(PARTS, 40, id), "")
	assert_eq(_money(), money + 3000)
	assert_eq(market.fund().balance, 17_000, "from the fund that replaces its fighters")
	assert_eq(_units(PARTS, id), 60)
	assert_eq(market.stock(PARTS), had + 40)


func test_a_raider_buys_goods_from_it() -> void:
	var id := _dock_shuttle({})
	var economy := galaxy.state.economy
	economy.ledger.mint(economy.wallet_of(raider), 1000, "test")
	var money := _money()
	assert_eq(_buy(PARTS, 10, id), "", "even its repair parts")
	assert_eq(_money(), money - 830)
	assert_eq(market.fund().balance, 20_830)
	assert_eq(_units(PARTS, id), 10)


func test_passing_cargo_round_makes_no_money() -> void:
	var id := _dock_shuttle({ORE: 100})
	var other := _join(raiders, 8)
	var economy := galaxy.state.economy
	for who in [raider, other]:
		economy.ledger.mint(economy.wallet_of(who), 20_000, "test")
	var before := _money() + _money(other)
	assert_eq(_sell(ORE, 100, id), "")
	var once := _money() + _money(other) - before
	for i in 5:
		assert_eq(_buy(ORE, 100, id, other), "")
		assert_eq(_sell(ORE, 100, id, other), "", "whoever bought it sells it (#97)")
	assert_lt(_money() + _money(other) - before, once)


func test_it_cannot_pay_more_than_it_has() -> void:
	var id := _dock_shuttle({PARTS: 800})
	var money := _money()
	var why := _sell(PARTS, 267, id)  # 20,025
	assert_string_contains(why, "can't pay")
	assert_string_contains(why, "20000", "how much it has")
	assert_eq([_money(), _units(PARTS, id), market.fund().balance], [money, 800, 20_000], "nothing moved")
	assert_eq(_sell(PARTS, 266, id), "", "no reserve: down to its last credits")
	assert_eq(market.fund().balance, 50)


func test_it_buys_no_more_than_it_wants_or_has_room_for() -> void:
	var id := _dock_shuttle({ORE: 900})
	galaxy.state.economy.ledger.mint(market.fund(), 1_000_000, "test")
	market.hold.add(ORE, 950)
	assert_string_contains(_sell(ORE, 51, id), "50 at most")
	market.hold.remove(ORE, 950)
	market.hold.capacity_m3 = market.hold.used_m3() + 5.0
	assert_string_contains(_sell(ORE, 6, id), "5 at most")
	assert_eq(_units(ORE, id), 900)
	assert_eq(_sell(ORE, 5, id), "")


# Who may ---------------------------------------------------------------------

func test_other_sides_do_not_trade_with_it_even_at_peace() -> void:
	var id := _dock_shuttle({ORE: 10})
	galaxy.factions.clear_scores()
	var visitor := _join(galaxy.factions.find_by_name("Proxima Colony"), 8)
	# A ship of the visitor's own, so only their side is in the way.
	for hangar in ShipStorage.all_of(carrier):
		for r in hangar.stored():
			if r.object_id == id:
				r.ownership = ShipOwnership.for_owner(visitor)
	assert_eq(_sell(ORE, 1, id, visitor), "it trades with its own side only")
	assert_eq(_buy(PARTS, 1, id, visitor), "it trades with its own side only")
	assert_eq(StoredHold.rows_for(visitor), [] as Array[Dictionary], "nor is it offered")
	assert_eq(_units(ORE, id), 10)


func test_a_raider_under_cover_sells_to_it() -> void:
	var id := _dock_shuttle({ORE: 10})
	raider.cover_faction_id = galaxy.factions.find_by_name("Earth Alliance").faction_id
	assert_eq(_sell(ORE, 10, id), "")


func test_an_outsider_who_passes_for_a_raider_does_not() -> void:
	var id := _dock_shuttle({ORE: 10})
	var spy := _join(galaxy.factions.find_by_name("Earth Alliance"), 8)
	spy.cover_faction_id = raiders.faction_id
	assert_ne(_sell(ORE, 1, id, spy), "")
	assert_eq(_units(ORE, id), 10)


func test_only_aboard_and_only_a_ship_kept_there() -> void:
	var id := _dock_shuttle({ORE: 10})
	galaxy.arrivals.server_tick(galaxy.state.arrivals["Raider carrier"].next_tick)
	var other: Ship = _carriers(galaxy)[1]
	var away := other.spawn_crew(Character.pilot_data("Away", raiders.faction_id, PEER, galaxy.ids.next_pilot(), 8))
	assert_eq(_sell(ORE, 1, id, away), "not aboard")
	assert_eq(_sell(ORE, 1, id, null), "not aboard")
	assert_eq(_sell(ORE, 1, 999_999), "no such ship stored here")
	assert_eq(_sell(ORE, 1, 0), "not at the helm of a ship docked here")
	assert_eq(_sell(ORE, -5, id), "nothing to trade")
	assert_eq(_sell(&"b5:nonsense", 1, id), "not traded here")
	assert_eq(_sell(ORE, 11, id), "not that many aboard")


# The carrier's fate ----------------------------------------------------------

func test_a_destroyed_carrier_trades_no_more() -> void:
	var id := _dock_shuttle({ORE: 10})
	var money := _money()
	carrier.destroy()
	assert_eq(_sell(ORE, 10, id), "Raider Carrier is gone", "a request in the frame it dies")
	assert_eq(_money(), money)


func test_it_trades_on_after_changing_zones() -> void:
	market.hold.add(ORE, 30)
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var pilot := raider.pilot_id
	carrier = ZoneTransfer.move(carrier, ran, Transform3D(Basis(), Vector3(0, 90_000, 0)), Vector3.ZERO, Vector3.ZERO)
	market = carrier.get_component(Market) as Market
	raider = galaxy.zones.character_by_pilot_id(pilot)
	assert_eq(market.stock(ORE), 30)
	assert_eq(market.target(ORE), 1000)
	var id := _dock_shuttle({ORE: 10})
	assert_eq(_sell(ORE, 10, id), "")
	assert_eq(market.fund().balance, 19_750)


func test_every_carrier_buys_from_its_own_fund() -> void:
	galaxy.arrivals.server_tick(galaxy.state.arrivals["Raider carrier"].next_tick)
	var second: Ship = _carriers(galaxy)[1]
	var m := second.get_component(Market) as Market
	assert_eq(m.goods(), market.goods())
	assert_eq(m.quote_sell(PARTS, 1), 75)
	var id := _dock_shuttle({ORE: 10})
	assert_eq(_sell(ORE, 10, id), "")
	assert_eq([market.fund().balance, m.fund().balance], [19_750, 20_000])


# Supplies and saves ----------------------------------------------------------

func test_it_starts_with_its_own_supplies_as_before() -> void:
	assert_eq(market.stock(PARTS), RepairParts.WANTED)
	assert_eq(LifeSupport.short_of(carrier), [] as Array[StringName])
	assert_eq(market.stock(ORE), 0)


func test_goods_and_money_come_back_from_a_save() -> void:
	var id := _dock_shuttle({ORE: 100})
	assert_eq(_sell(ORE, 60, id), "")
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, 5000), OK)
	var parts := market.stock(PARTS)
	remove_child(galaxy)
	galaxy.free()
	assert_eq(WorldSave.migrate(store), OK)
	galaxy = _new_galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	carrier = _carriers(galaxy)[0]
	market = carrier.get_component(Market) as Market
	assert_eq([market.stock(ORE), market.stock(PARTS)], [60, parts])
	assert_eq(market.fund().balance, 18_500, "neither refilled nor paid twice")
	assert_eq(_units(ORE, id), 40)
	assert_eq([market.target(ORE), market.quote_sell(ORE, 1), market.quote_buy(ORE, 1)], [1000, 25, 28])


# Other worlds ----------------------------------------------------------------

func test_stations_are_no_partners_of_it_for_npcs() -> void:
	assert_null(CommanderCargo.send_one(galaxy, 0, carrier), "its hacked shuttles are the players'")
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.is_station and ship.get_component(Market):
				assert_ne(ship, carrier)


func test_an_arenas_carrier_does_not_trade() -> void:
	# PvE's: a wave's carrier has no scenario entry, and supplies are unlimited.
	galaxy.spawns.rules.unlimited_craft = true
	var wave := Content.instantiate(&"b5:raider_carrier") as Ship
	wave.ship_id = galaxy.ids.next_ship()
	wave.position = Vector3(0, 90_000, 0)
	galaxy.zones.hyperspace().add_ship(wave)
	galaxy.life_support.provision(wave)
	RepairParts.provision(wave)
	assert_eq((wave.get_component(Market) as Market).goods(), [] as Array[StringName])


func test_the_trade_key_goes_to_the_trade_console_but_never_from_a_turret() -> void:
	var trade := TradeScreen.console_of(carrier)
	assert_eq(trade, carrier.get_node("Consoles/Trade"))
	(carrier.get_node("Consoles/ReadyRoom") as Console).occupy(raider)
	assert_true(TradeScreen.may_go_to_console(raider))
	assert_false(TradeScreen.at_console(raider), "it does not open by itself")
	raider.current_console.vacate()
	assert_true(TradeScreen.may_go_to_console(raider), "just docked, at no console")
	var gunner := (carrier.get_node("Consoles/Turret1") as Console).occupant
	assert_false(TradeScreen.may_go_to_console(gunner))
	assert_false(TradeScreen.may_go_to_console(null))
	assert_eq(trade.take(raider), "")
	assert_true(TradeScreen.at_console(raider))


func test_a_client_shows_the_same_totals_from_what_it_was_sent() -> void:
	var client := autofree(Market.new()) as Market  # No hold: a client's.
	client.pays_share = market.pays_share
	client.markup = market.markup
	client.apply_state(market.offers())
	assert_eq([client.price(PARTS), client.quote_buy(PARTS, 7), client.quote_sell(PARTS, 7)],
			[market.price(PARTS), market.quote_buy(PARTS, 7), market.quote_sell(PARTS, 7)])
