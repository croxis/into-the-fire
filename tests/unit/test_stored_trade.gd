extends GutTest
## Hangars slice 6 (#49): a player aboard a station trades with its Market using
## the hold of a small ship kept in its hangar (a cargo shuttle docked in Babylon
## 5's main hangar). The stored record's cargo changes; money moves as for a
## docked capital ship. The server checks, on every trade, that the trader is
## aboard, may use the ship (AccessRules) and that it is still stored there; a
## launch and a trade never both get the same goods.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const STARFURY := &"b5:aurora_starfury"
const WATER := &"b5:water"
const LUXURY := &"b5:luxury_foods"
const PEER := 1  # The host's own player: request_trade with no peer is sent by 1.

var galaxy: Galaxy
var system: System
var ea: Faction
var b5: Ship
var market: Market
var shuttle_id := 0
var trader: Character


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	b5 = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	system.add_station(b5)
	b5.faction_id = ea.faction_id
	market = b5.get_component(Market) as Market
	market.open({WATER: 1000, LUXURY: 100} as Dictionary[StringName, int],
			{WATER: 500, LUXURY: 50} as Dictionary[StringName, int])
	var economy := galaxy.state.economy
	economy.ledger.mint(market.fund(), 100_000, "test")
	shuttle_id = _stow(SHUTTLE, {WATER: 40})
	trader = _player("Trader", PEER)
	economy.ledger.mint(economy.wallet_of(trader), 10_000, "test")


## A ship of [param content_id] of Babylon 5's side, carrying [param cargo],
## docks there and is kept in a hangar. Its ID.
func _stow(content_id: StringName, cargo := {}) -> int:
	var ship: Ship = Content.instantiate(content_id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = ea.faction_id
	for id: StringName in cargo:
		ship.cargo.add(id, cargo[id])
	assert_true(DockingPolicy.bring_aboard(b5, ship), "docked")
	return ship.ship_id


## A player of [param side] (Earth Alliance) aboard Babylon 5, on [param peer].
func _player(player_name: String, peer: int, side: Faction = null) -> Character:
	side = side if side else ea
	var players: Players = galaxy.get_node("Players")
	players.check_player(player_name, "pw", peer)
	return b5.get_node("CrewMultiplayerSpawner").spawn(Character.pilot_data(player_name, side.faction_id,
			peer, galaxy.ids.next_pilot(), players.find_player_by_netid(peer).player_id))


func _record(id := shuttle_id) -> ObjectRecord:
	for hangar in ShipStorage.all_of(b5):
		for r in hangar.stored():
			if r.object_id == id:
				return r
	return null


## The shuttle's 40 water become the trader's own, dear enough that no sale makes a profit.
func _bought_by_trader() -> void:
	_record().cargo.lots.assign([CargoPayers.wallet_payer(trader).with(WATER, 40, 4000)])


func _cargo(id := shuttle_id) -> Dictionary:
	var r := _record(id)
	var out := {}
	if r and r.cargo:
		for good: StringName in r.cargo.units:
			if r.cargo.units[good] > 0:
				out[good] = r.cargo.units[good]
	return out


func _wallet(who := trader) -> int:
	return galaxy.state.economy.wallet_of(who).balance


func _buy(count: int, good := WATER, id := shuttle_id, who := trader) -> String:
	return market.trade(who, good, count, false, 1_000_000, false, id)


func _sell(count: int, good := WATER, id := shuttle_id, who := trader) -> String:
	return market.trade(who, good, count, true, 0, false, id)


func _launched() -> Ship:
	for ship in system.get_ships():
		if ship.is_spawning and not ship.is_queued_for_deletion():
			return ship
	return null


func test_buying_fills_the_stored_ships_hold_and_charges_the_wallet() -> void:
	var price := market.quote_buy(WATER, 10)
	var fund := market.fund().balance
	assert_eq(_buy(10), "")
	assert_eq(_cargo(), {WATER: 50}, "into the kept shuttle")
	assert_eq(_wallet(), 10_000 - price, "paid")
	assert_eq(market.fund().balance, fund + price, "to the station's fund")
	assert_eq(market.stock(WATER), 490, "out of the station's hold")


func test_selling_empties_the_stored_ships_hold_and_pays_the_wallet() -> void:
	_bought_by_trader()
	var price := market.quote_sell(WATER, 15)
	assert_eq(_sell(15), "")
	assert_eq(_cargo(), {WATER: 25})
	assert_eq(_wallet(), 10_000 + price)
	assert_eq(market.stock(WATER), 515)


func test_a_trade_fails_whole_when_the_hold_is_too_small() -> void:
	galaxy.state.economy.ledger.mint(galaxy.state.economy.wallet_of(trader), 1_000_000, "test")
	market.open({WATER: 5000} as Dictionary[StringName, int], {} as Dictionary[StringName, int])
	market.hold.add(WATER, 2000)
	var before := _wallet()
	assert_eq(_buy(961), "room for only 960")
	assert_eq(_cargo(), {WATER: 40}, "nothing moved")
	assert_eq(_wallet(), before)
	assert_eq(_buy(960), "")
	assert_eq(_cargo(), {WATER: 1000}, "full")


func test_a_faction_budget_pays_as_for_a_docked_ship() -> void:
	var economy := galaxy.state.economy
	ea.leader_id = trader.pilot_id
	economy.ledger.mint(economy.treasury(ea), 5000, "test")
	var price := market.quote_buy(WATER, 10)
	assert_eq(market.trade(trader, WATER, 10, false, 1_000_000, true, shuttle_id), "")
	assert_eq(economy.treasury(ea).balance, 5000 - price, "the treasury paid")
	assert_eq(_wallet(), 10_000, "not the wallet")
	assert_eq(_cargo(), {WATER: 50})


func test_only_a_player_aboard_the_station_trades_from_its_hangar() -> void:
	var elsewhere: Ship = Content.instantiate(&"b5:hyperion")
	elsewhere.ship_id = galaxy.ids.next_ship()
	system.add_ship(elsewhere)
	elsewhere.faction_id = ea.faction_id
	var outside := elsewhere.spawn_crew(Character.pilot_data("Outside", ea.faction_id, 0, galaxy.ids.next_pilot()))
	assert_eq(_buy(5, WATER, shuttle_id, outside), "not aboard")
	assert_eq(_cargo(), {WATER: 40})


func test_a_ship_not_in_this_stations_hangars_is_refused() -> void:
	assert_eq(_buy(5, WATER, 987654), "no such ship stored here")
	assert_eq(_buy(5, WATER, b5.ship_id), "no such ship stored here", "the station itself")
	assert_eq(_wallet(), 10_000)


func test_a_ship_the_player_may_not_use_is_refused() -> void:
	_record().ownership = ShipOwnership.for_pilot(trader.pilot_id + 100)
	assert_eq(_buy(5), "not yours")
	assert_eq(_sell(5), "not yours")
	assert_eq(_cargo(), {WATER: 40}, "nothing moved")
	assert_eq(_wallet(), 10_000)


func test_another_sides_player_may_not_use_a_faction_ship() -> void:
	var raiders := galaxy.factions.create("Traders", true)
	var visitor := _player("Visitor", 5, raiders)
	galaxy.state.economy.ledger.mint(galaxy.state.economy.wallet_of(visitor), 1000, "test")
	assert_eq(_sell(5, WATER, shuttle_id, visitor), "not yours")
	assert_eq(_cargo(), {WATER: 40})


func test_a_hostile_trader_is_refused() -> void:
	var raiders := galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(raiders, ea, -30)
	var raider := _player("Raider", 6, raiders)
	_record().ownership = ShipOwnership.for_owner(raider)  # Theirs, so access isn't the refusal.
	assert_eq(_sell(5, WATER, shuttle_id, raider), "hostile ships don't trade here")
	assert_eq(_cargo(), {WATER: 40})


func test_a_launched_ship_takes_the_traded_cargo_and_trading_after_it_is_refused() -> void:
	assert_eq(_buy(10), "")
	assert_eq(ShipLaunch.launch(b5, trader, galaxy.ids, shuttle_id), "", "launched")
	var out := _launched()
	assert_not_null(out)
	if out == null:
		return
	assert_eq(out.ship_id, shuttle_id)
	assert_eq(out.cargo.units(WATER), 50, "the cargo as traded")
	assert_null(_record(), "no longer stored")
	var stock := market.stock(WATER)
	var wallet := _wallet()
	# The trader is aboard the shuttle now; another player still on the station tries.
	var other := _player("Other", 7)
	assert_eq(_buy(5, WATER, shuttle_id, other), "no such ship stored here")
	assert_eq(out.cargo.units(WATER), 50, "nothing duplicated into the flying ship")
	assert_eq(market.stock(WATER), stock)
	assert_eq(_wallet(), wallet)


func test_a_trade_while_a_launch_waits_for_a_bay_goes_with_the_ship() -> void:
	var inbound: Ship = Content.instantiate(SHUTTLE)
	inbound.ship_id = galaxy.ids.next_ship()
	system.add_ship(inbound)
	inbound.faction_id = ea.faction_id
	inbound.place(Transform3D(Basis(), Vector3(0, 0, -20000)))
	var room := b5.ready_room()
	room.min_rank = 0
	assert_eq(room.take(trader), "", "in the ready room, where a waiting launch waits")
	assert_not_null(b5.deck.request_dock(inbound), "the main bay is held for a ship coming in")
	assert_eq(ShipLaunch.launch(b5, trader, galaxy.ids, shuttle_id), ShipLaunch.NO_FREE_BAY)
	assert_true(b5.deck.queue_launch(trader, shuttle_id), "waiting for the bay")
	_bought_by_trader()
	assert_eq(_sell(30), "", "still stored: it trades")
	b5.deck.release(inbound)
	b5.deck.update(NetworkTime.tick + 1000)
	var out := _launched()
	assert_not_null(out, "the waiting launch went")
	if out == null:
		return
	assert_eq(out.cargo.units(WATER), 10, "launched with the cargo left after the sale")
	assert_eq(market.stock(WATER), 530, "the 30 sold are the station's, once")


func test_the_request_rpc_takes_the_trader_from_the_connection() -> void:
	watch_signals(market)
	market.request_trade(WATER, 10, false, 1_000_000, false, shuttle_id)
	assert_signal_emitted_with_parameters(market, "trade_answered", [""])
	assert_eq(_cargo(), {WATER: 50})
	_record().ownership = ShipOwnership.for_pilot(trader.pilot_id + 100)
	market.request_trade(WATER, 10, false, 1_000_000, false, shuttle_id)
	assert_signal_emitted_with_parameters(market, "trade_answered", ["not yours"])
	assert_eq(_cargo(), {WATER: 50})


func test_the_purse_lists_the_stored_holds_the_player_may_use() -> void:
	var fury_id := _stow(STARFURY)
	var purse := galaxy.purse
	var rows: Array = purse.purse_of(trader).holds
	var ids := rows.map(func(row: Dictionary) -> int: return row.id)
	assert_true(shuttle_id in ids, "the shuttle")
	assert_false(fury_id in ids, "a fighter's half cubic metre is no trader's hold")
	assert_false(0 in ids, "never a stocked ship without an ID")
	var row: Dictionary = rows[ids.find(shuttle_id)]
	assert_eq(row.cargo, {WATER: 40})
	assert_eq(row.capacity, 1000.0)
	assert_eq(row.content_id, String(SHUTTLE))
	_record().ownership = ShipOwnership.for_pilot(trader.pilot_id + 100)
	assert_eq(purse.purse_of(trader).holds, [], "not one they may not use")


func test_the_purse_lists_no_holds_where_the_market_trades_nothing() -> void:
	for id in market.goods():
		market.hold.set_target(id, 0)
	assert_eq(galaxy.purse.purse_of(trader).holds, [])


func test_an_arenas_unlimited_hangar_still_trades_and_launches_the_cargo() -> void:
	galaxy.spawns.rules.unlimited_craft = true
	assert_eq(_buy(10), "")
	assert_eq(_cargo(), {WATER: 50})
	assert_eq(ShipLaunch.launch(b5, trader, galaxy.ids, shuttle_id), "")
	var out := _launched()
	assert_not_null(out)
	if out:
		assert_eq(out.cargo.units(WATER), 50)


func test_a_refused_trade_leaves_a_record_without_cargo_as_it_was() -> void:
	_record().cargo = null
	assert_eq(_sell(1), "not that many aboard")
	assert_null(_record().cargo, "no empty cargo made up for it (a type with no hold would warn on load)")


func test_the_purse_lists_no_holds_to_a_hostile_player() -> void:
	var raiders := galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(raiders, ea, -30)
	var raider := _player("Raider", 6, raiders)
	_record().ownership = ShipOwnership.for_owner(raider)
	assert_eq(galaxy.purse.purse_of(raider).holds, [], "they couldn't trade with it")
