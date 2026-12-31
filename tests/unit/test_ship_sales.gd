extends GutTest
## Economy slice 7c (#35; owner 2026-12-22): stations sell the small ships
## their hangars hold for them, keeping a minimum they won't sell below
## (Babylon 5: 28 Starfuries and 3 cargo shuttles; trade stations: 3 shuttles).
## Babylon 5 is stocked with 30 Starfuries and every station with 6 shuttles,
## so the extras are for sale. A buyer pays from their wallet (the ship is
## theirs) or their faction's budget (their faction's). A player sells their
## own ship back for 75% of its price, less its damage; the station then owns it.

const PLAYER_ID := 3
const STARFURY := &"b5:aurora_starfury"
const SHUTTLE := &"b5:ea_shuttle_cargo"

var galaxy: Galaxy


func before_each() -> void:
	NetworkTime._tick = 0
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	assert_true(galaxy.start_new_world())


func after_each() -> void:
	NetworkTime._tick = 0


func _station(station_name: String) -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.name == station_name:
				return ship
	return null


func _b5() -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if Content.registry.id_of(ship.scene_file_path) == &"b5:babylon_5":
				return ship
	return null


func _fund(station: Ship) -> int:
	return galaxy.state.economy.ledger.account(Account.Owner.STATION, station.ship_id,
			Account.FUND_OPERATING).balance


## A player enters the world aboard [param station], of [param faction_name]
## (default: the station's side), with [param money] in their wallet.
func _player(station: Ship, money := 10000, faction_name := "") -> Character:
	var faction := galaxy.factions.find_by_name(faction_name) if faction_name \
			else galaxy.factions.get_by_id(station.faction_id)
	var c := galaxy.spawns.enter_world(station, "Ann", faction, 0, PLAYER_ID)
	assert_not_null(c)
	var wallet := galaxy.state.economy.wallet_of(c)
	galaxy.state.economy.ledger.mint(wallet, money - wallet.balance, "test") if money > wallet.balance \
			else galaxy.state.economy.ledger.sink(wallet, wallet.balance - money, "test")
	return c


func _count(station: Ship, content_id: StringName) -> int:
	var n := 0
	for hangar in ShipStorage.all_of(station):
		for r in hangar.stored():
			if r.content_id == content_id:
				n += 1
	return n


func _owned_by(station: Ship, pilot_id: int) -> Array[ObjectRecord]:
	var out: Array[ObjectRecord] = []
	for hangar in ShipStorage.all_of(station):
		for r in hangar.stored():
			if r.ownership and r.ownership.owned_by(galaxy.zones.character_by_pilot_id(pilot_id)):
				out.append(r)
	return out


# Stock ------------------------------------------------------------------------

func test_babylon_5_and_the_trade_stations_are_stocked() -> void:
	assert_eq(_count(_b5(), STARFURY), 30, "28 in the cobra bays, 2 in the main hangar")
	assert_eq(_count(_b5(), SHUTTLE), 6)
	for name in ["Io Trade Station", "Europa Trade Station", "Ganymede Trade Station", "Callisto Trade Station"]:
		# Io also keeps a trading company's two (Interplanetary Expeditions), not its own.
		assert_eq(_count(_station(name), SHUTTLE), 8 if name == "Io Trade Station" else 6, name)
	assert_eq(ShipSales.offers(_station("Io Trade Station")), [
		{"content_id": SHUTTLE, "available": 3, "price": HangarUpkeep.replacement_price(SHUTTLE)},
	], "and doesn't sell them")


func test_what_is_for_sale_is_the_stock_above_the_minimum() -> void:
	var offers := ShipSales.offers(_b5())
	assert_eq(offers, [
		{"content_id": SHUTTLE, "available": 3, "price": HangarUpkeep.replacement_price(SHUTTLE)},
		{"content_id": STARFURY, "available": 2, "price": HangarUpkeep.replacement_price(STARFURY)},
	])
	assert_eq(ShipSales.offers(_station("Europa Trade Station")), [
		{"content_id": SHUTTLE, "available": 3, "price": HangarUpkeep.replacement_price(SHUTTLE)},
	])


# Buying -----------------------------------------------------------------------

func test_buying_from_the_wallet_makes_the_ship_yours() -> void:
	var b5 := _b5()
	var ann := _player(b5)
	var price := HangarUpkeep.replacement_price(SHUTTLE)
	var fund := _fund(b5)
	assert_eq(ShipSales.buy(b5, ann, SHUTTLE, false), "")
	assert_eq(galaxy.state.economy.wallet_of(ann).balance, 10000 - price)
	assert_eq(_fund(b5), fund + price, "to the station's operating fund")
	var mine := _owned_by(b5, ann.pilot_id)
	assert_eq(mine.size(), 1)
	assert_true(mine[0].ownership.is_private())
	assert_eq(mine[0].ownership.owner_player_id, PLAYER_ID, "hers as a player: kept after a respawn")
	assert_eq(mine[0].content_id, SHUTTLE)
	assert_eq(_count(b5, SHUTTLE), 6, "still in the hangar, now hers")
	assert_eq(ShipSales.offers(b5)[0].available, 2)


func test_no_sale_below_the_minimum() -> void:
	var b5 := _b5()
	var ann := _player(b5, 100000, "Earth Alliance")  # No military: a fighter assigned to her would be one fewer for sale.
	assert_eq(ShipSales.buy(b5, ann, STARFURY, false), "")
	assert_eq(ShipSales.buy(b5, ann, STARFURY, false), "")
	assert_eq(ShipSales.buy(b5, ann, STARFURY, false), "none for sale")


func test_not_without_the_money() -> void:
	var b5 := _b5()
	var ann := _player(b5, 10)
	assert_eq(ShipSales.buy(b5, ann, SHUTTLE, false), "not enough money")
	assert_eq(_owned_by(b5, ann.pilot_id).size(), 0)


func test_buying_with_the_faction_budget_makes_it_the_factions() -> void:
	var b5 := _b5()
	var ann := _player(b5)
	var faction := ann.faction
	var treasury := galaxy.state.economy.treasury(faction)
	galaxy.state.economy.ledger.mint(treasury, 100000, "test")
	galaxy.state.economy.set_spending_rules(faction, 0, 100000, 100000)
	var before := treasury.balance
	assert_eq(ShipSales.buy(b5, ann, SHUTTLE, true), "")
	assert_eq(treasury.balance, before - HangarUpkeep.replacement_price(SHUTTLE))
	assert_eq(galaxy.state.economy.wallet_of(ann).balance, 10000, "not her money")
	var theirs: int = ShipSales.offers(b5)[0].available
	assert_eq(theirs, 2)
	var bought: Array[ObjectRecord] = []
	for hangar in ShipStorage.all_of(b5):
		for r in hangar.stored():
			if r.ownership and r.ownership.owner_faction_id == faction.faction_id and r.ownership.home_id == 0:
				bought.append(r)
	assert_eq(bought.size(), 1, "her faction's, not the station's stock")
	assert_eq(bought[0].ownership.assigned_pilot_id, ann.pilot_id, "flown by the buyer")
	bought[0].ownership.home_id = b5.ship_id  # As its first launch from here bases it (ShipLaunch).
	assert_eq(ShipSales.offers(b5)[0].available, 2, "still not for sale once based here")


func test_a_faction_spend_needing_approval_is_refused() -> void:
	var b5 := _b5()
	var ann := _player(b5)
	var faction := ann.faction
	galaxy.state.economy.ledger.mint(galaxy.state.economy.treasury(faction), 100000, "test")
	galaxy.state.economy.set_spending_rules(faction, 0, 100000, 100)
	assert_ne(ShipSales.buy(b5, ann, SHUTTLE, true), "")
	assert_eq(ShipSales.offers(b5)[0].available, 3, "nothing sold")


func test_hostile_visitors_and_others_elsewhere_may_not_buy() -> void:
	var b5 := _b5()
	var ann := _player(b5)
	assert_eq(ShipSales.buy(_station("Europa Trade Station"), ann, SHUTTLE, false), "not aboard")
	assert_eq(ShipSales.buy(b5, ann, &"b5:no_such_ship", false), "none for sale")


# Selling back -----------------------------------------------------------------

func test_selling_back_pays_75_percent_less_damage_and_the_station_owns_it() -> void:
	var b5 := _b5()
	var ann := _player(b5)
	assert_eq(ShipSales.buy(b5, ann, SHUTTLE, false), "")
	var mine := _owned_by(b5, ann.pilot_id)[0]
	mine.health = ObjectRecord.Hull.new()
	var full := int(Content.registry.scene_property(SHUTTLE, &"max_health", 100))
	mine.health.hull = full / 2
	var price := HangarUpkeep.replacement_price(SHUTTLE)
	var expected := floori(price * 0.75 * (float(full / 2) / full))
	assert_eq(ShipSales.sell_price(mine), expected)
	var wallet := galaxy.state.economy.wallet_of(ann).balance
	var fund := _fund(b5)
	assert_eq(ShipSales.sell(b5, ann, mine.object_id), "")
	assert_eq(galaxy.state.economy.wallet_of(ann).balance, wallet + expected)
	assert_eq(_fund(b5), fund - expected)
	assert_false(mine.ownership.is_private())
	assert_eq(mine.ownership.owner_faction_id, b5.faction_id)
	assert_eq(mine.ownership.home_id, b5.ship_id, "the station's stock again")
	assert_eq(ShipSales.offers(b5)[0].available, 3)


func test_only_your_own_ship_is_yours_to_sell() -> void:
	var b5 := _b5()
	var ann := _player(b5)
	var stock: ObjectRecord = ShipStorage.all_of(b5)[0].stored()[0]
	ShipStorage.number_stored([b5] as Array[SpaceObject], galaxy.ids)
	assert_eq(ShipSales.sell(b5, ann, stock.object_id), "not yours")
	assert_eq(ShipSales.sell(b5, ann, 999999), "not here")


func test_a_station_short_of_money_buys_nothing_back() -> void:
	var b5 := _b5()
	var ann := _player(b5)
	assert_eq(ShipSales.buy(b5, ann, SHUTTLE, false), "")
	var mine := _owned_by(b5, ann.pilot_id)[0]
	var ledger := galaxy.state.economy.ledger
	ledger.sink(ledger.account(Account.Owner.STATION, b5.ship_id, Account.FUND_OPERATING), _fund(b5), "test")
	assert_eq(ShipSales.sell(b5, ann, mine.object_id), "the station can't pay")
	assert_true(mine.ownership.is_private(), "still hers")


func test_nothing_is_sold_in_an_arena() -> void:
	var b5 := _b5()
	var ann := _player(b5)
	galaxy.spawns.rules.unlimited_craft = true
	assert_eq(ShipSales.offers(b5), [])
	assert_eq(ShipSales.buy(b5, ann, SHUTTLE, false), "no sales here")


# The ship vendor console --------------------------------------------------------

## A player logged in on this machine's peer, at [param station]'s ship vendor,
## with [param money] in their wallet: the host asking itself, as RPCs from a
## remote peer are answered the same way.
func _seated(station: Ship, money := 10000) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player("Ann", "pw", multiplayer.get_unique_id())
	var player: Player = players.get_node("Ann")
	var c := galaxy.spawns.enter_world(station, "Ann", galaxy.factions.get_by_id(station.faction_id),
			multiplayer.get_unique_id(), player.player_id)
	assert_eq(c.current_console, station.ready_room(), "spawned in the ready room")
	assert_eq(_console(station).take(c), "")
	var wallet := galaxy.state.economy.wallet_of(c)
	galaxy.state.economy.ledger.mint(wallet, money - wallet.balance, "test") if money > wallet.balance \
			else galaxy.state.economy.ledger.sink(wallet, wallet.balance - money, "test")
	return c


func _console(station: Ship) -> Console:
	return station.get_node("Consoles/ShipVendor") as Console


func _vendor(station: Ship) -> ShipVendorCapability:
	return _console(station).get_capability(ShipVendorCapability) as ShipVendorCapability


func test_what_sells_ships_has_a_ship_vendor() -> void:
	var sellers := 0
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ShipSales.offers(ship).is_empty():
				continue
			sellers += 1
			assert_not_null(ship.get_node_or_null("Consoles/ShipVendor"), ship.name)
	assert_gt(sellers, 5, "Babylon 5, the trade stations, the Raider carrier")


func test_the_vendor_is_told_what_is_for_sale() -> void:
	var europa := _station("Europa Trade Station")
	_seated(europa)
	_vendor(europa).request_lists()
	assert_eq(_vendor(europa).offers, [
		{"content_id": String(SHUTTLE), "available": 3, "price": HangarUpkeep.replacement_price(SHUTTLE)},
	])
	assert_eq(_vendor(europa).own_ships, [], "none of hers here")


func test_a_player_buys_and_sells_back_at_the_vendor() -> void:
	var europa := _station("Europa Trade Station")
	var ann := _seated(europa)
	_vendor(europa).request_buy_ship(String(SHUTTLE), false)
	var mine := _owned_by(europa, ann.pilot_id)
	assert_eq(mine.size(), 1, "bought")
	assert_string_contains(europa.comms.reply, "Bought")
	assert_eq(_vendor(europa).offers[0].available, 2, "the lists sent again")
	assert_eq(_vendor(europa).own_ships.size(), 1, "her own ship only")
	assert_eq(int(_vendor(europa).own_ships[0].id), mine[0].object_id)
	assert_eq(int(_vendor(europa).own_ships[0].sell_price), ShipSales.sell_price(mine[0]))
	_vendor(europa).request_sell_ship(mine[0].object_id)
	assert_false(mine[0].ownership.is_private(), "sold back")
	assert_string_contains(europa.comms.reply, "Sold")
	assert_eq(_vendor(europa).own_ships, [])


func test_a_bought_ship_is_hers_in_the_ready_room() -> void:
	var europa := _station("Europa Trade Station")
	var ann := _seated(europa)
	_vendor(europa).request_buy_ship(String(SHUTTLE), false)
	assert_eq(europa.ready_room().take(ann), "")
	var room := europa.ready_room().get_capability(HangarCapability) as HangarCapability
	room.request_ships()
	var hers := room.choices.filter(func(r: Dictionary) -> bool: return r.get("yours", false))
	assert_eq(hers.size(), 1)
	assert_eq(int(hers[0].id), _owned_by(europa, ann.pilot_id)[0].object_id)


func test_a_refused_purchase_is_told() -> void:
	var europa := _station("Europa Trade Station")
	_seated(europa, 10)
	_vendor(europa).request_buy_ship(String(SHUTTLE), false)
	assert_eq(europa.comms.reply, "Purchase refused: not enough money")


func test_nobody_away_from_the_vendor_buys_or_sells() -> void:
	var europa := _station("Europa Trade Station")
	var ann := _seated(europa)
	assert_eq(europa.ready_room().take(ann), "")
	_vendor(europa).request_buy_ship(String(SHUTTLE), false)
	assert_eq(_owned_by(europa, ann.pilot_id).size(), 0)
	_vendor(europa).request_lists()
	assert_eq(_vendor(europa).offers, [], "and is told nothing")
	assert_eq(ShipSales.buy(europa, ann, SHUTTLE, false), "")
	_vendor(europa).request_sell_ship(_owned_by(europa, ann.pilot_id)[0].object_id)
	assert_eq(_owned_by(europa, ann.pilot_id).size(), 1, "not sold")


func test_a_friendly_visitor_may_use_the_vendor() -> void:
	var b5 := _b5()
	var visitor := _player(b5)
	visitor.faction_id = galaxy.factions.create("Traders").faction_id
	assert_eq(_console(b5).refusal(visitor), "")
	visitor.faction_id = galaxy.factions.find_by_name("Raiders").faction_id
	visitor.cover_faction_id = 0
	assert_ne(_console(b5).refusal(visitor), "", "not a hostile one")


func test_the_vendor_hud_buys_and_sells_what_is_picked() -> void:
	var europa := _station("Europa Trade Station")
	var ann := _seated(europa)
	var hud: Control = _console(europa).hud_scene.instantiate()
	hud.bind_console(_console(europa))  # Before it is in the tree, as HudLayer.show_console does.
	add_child_autofree(hud)
	await wait_process_frames(2)  # The ask is deferred.
	var list := hud.find_child("ForSale", true, false) as ItemList
	var buy := hud.find_child("Buy", true, false) as Button
	var own := hud.find_child("OwnShips", true, false) as ItemList
	var sell := hud.find_child("Sell", true, false) as Button
	assert_eq(list.item_count, 1)
	assert_string_contains(list.get_item_text(0), "Ea Shuttle Cargo")
	assert_string_contains(list.get_item_text(0), "%d cr" % HangarUpkeep.replacement_price(SHUTTLE))
	assert_eq(own.item_count, 0)
	assert_true(buy.disabled, "nothing picked for her")
	list.select(0)
	list.item_selected.emit(0)
	assert_false(buy.disabled)
	buy.pressed.emit()
	assert_eq(_owned_by(europa, ann.pilot_id).size(), 1, "bought with her wallet")
	assert_eq(own.item_count, 1)
	_vendor(europa).request_lists()  # As the HUD's timer does.
	assert_true(list.is_selected(0), "her pick is kept")
	assert_true(sell.disabled, "nothing to sell until she picks it")
	own.select(0)
	own.item_selected.emit(0)
	assert_false(sell.disabled)
	sell.pressed.emit()
	assert_eq(_owned_by(europa, ann.pilot_id).size(), 0, "sold back")
	assert_true(sell.disabled)


func test_a_hostile_visitor_may_not_buy() -> void:
	var b5 := _b5()
	var raider := _player(b5, 10000, "Raiders")
	raider.cover_faction_id = 0  # Known for a Raider: they start here under cover (UndercoverStart).
	assert_eq(ShipSales.buy(b5, raider, SHUTTLE, false), "hostile")


func test_another_players_ship_is_not_yours_to_sell() -> void:
	var b5 := _b5()
	var ann := _player(b5)
	var theirs: ObjectRecord = ShipStorage.all_of(b5)[0].stored()[0]
	ShipStorage.number_stored([b5] as Array[SpaceObject], galaxy.ids)
	theirs.ownership = ShipOwnership.new()
	theirs.ownership.owner_player_id = PLAYER_ID + 100
	assert_eq(ShipSales.sell(b5, ann, theirs.object_id), "not yours")
	assert_eq(theirs.ownership.owner_player_id, PLAYER_ID + 100, "still theirs")
