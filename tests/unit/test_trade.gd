extends GutTest
## Docked trade (economy slice 3, #31): a ship held at a station's dock buys
## from and sells to its Market; the server checks who asks, where they are and
## what they can pay, and a trade happens whole or not at all.

var galaxy: Galaxy
var system: System
var ea: Faction
var station: Ship
var market: Market
var ship: Ship
var pilot: Character


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance")
	system = Content.instantiate(&"b5:sol_system") as System
	galaxy.zones.add_system(system)
	station = Content.instantiate(&"b5:ea_trade_station")
	station.ship_id = galaxy.ids.next_ship()
	market = _equip(station, 1000.0)
	system.add_station(station)
	station.faction_id = ea.faction_id
	# Water is 5 to 20 credits; half full: 12.5, rounded to 13.
	market.hold.set_target(&"b5:water", 100)
	market.hold.add(&"b5:water", 50)
	ship = Content.instantiate(&"b5:hyperion")
	ship.ship_id = galaxy.ids.next_ship()
	ship.cargo.capacity_m3 = 30.0
	system.add_ship(ship)
	ship.faction_id = ea.faction_id
	pilot = _aboard(ship, 7)
	var helm := ship.get_node("Consoles/Helm") as Console
	helm.min_rank = 0
	assert_eq(helm.take(pilot), "", "at the helm")
	ship.docking.dock_at(station.get_node("CapitalDock"), NetworkTime.tick)
	galaxy.state.economy.ledger.mint(_wallet(), 1000, "test")
	galaxy.state.economy.ledger.mint(market.fund(), 1000, "test")


## Gives [param at] a hold and a market, or empties those its scene has. By
## node, not get_component: an object lists its components once, on first ask.
func _equip(at: Ship, capacity: float) -> Market:
	var hold := at.get_node_or_null("CargoHold") as CargoHold
	if hold == null:
		hold = CargoHold.new()
		at.add_child(hold)
	hold.capacity_m3 = capacity
	var made := at.get_node_or_null("Market") as Market
	if made == null:
		made = Market.new()
		at.add_child(made)
	return made


func _aboard(at: Ship, player_id: int) -> Character:
	var c := at.spawn_crew(Character.pilot_data("Pilot %d" % player_id, ea.faction_id, 0, galaxy.ids.next_pilot()))
	c._player_pilot_id = player_id
	return c


func _wallet() -> Account:
	return galaxy.state.economy.wallet_of(pilot)


func _cargo() -> CargoHold:
	return ship.get_component(CargoHold) as CargoHold


## Water aboard that the pilot paid for: [param cost], or what it sells for, so there is no
## profit to share (test_cargo_shares has those).
func _load(count: int, cost := -1) -> void:
	var paid := cost if cost >= 0 else market.quote_sell(&"b5:water", count)
	_cargo().put(CargoPayers.wallet_payer(pilot).with(&"b5:water", count, paid))


func _buy(count: int, id := &"b5:water") -> String:
	return market.trade(pilot, id, count, false, 1_000_000)


func _sell(count: int, id := &"b5:water") -> String:
	return market.trade(pilot, id, count, true, 0)


func _assert_nothing_moved(why: String) -> void:
	assert_eq(_wallet().balance, 1000, why)
	assert_eq(market.fund().balance, 1000, why)
	assert_eq(market.hold.units(&"b5:water"), 50, why)
	assert_eq(_cargo().units(&"b5:water"), 0, why)


func test_buying_moves_cargo_and_money() -> void:
	var cost := market.quote_buy(&"b5:water", 10)
	assert_eq(_buy(10), "")
	assert_eq(_cargo().units(&"b5:water"), 10)
	assert_eq(market.hold.units(&"b5:water"), 40)
	assert_eq(_wallet().balance, 1000 - cost)
	assert_eq(market.fund().balance, 1000 + cost, "to the station's operating fund")


func test_selling_moves_cargo_and_money_back() -> void:
	_load(10)
	var worth := market.quote_sell(&"b5:water", 10)
	assert_eq(_sell(10), "")
	assert_eq(_cargo().units(&"b5:water"), 0)
	assert_eq(market.hold.units(&"b5:water"), 60)
	assert_eq(_wallet().balance, 1000 + worth)
	assert_eq(market.fund().balance, 1000 - worth)


func test_buying_and_selling_back_at_a_station_gains_nothing() -> void:
	_buy(20)
	_sell(20)
	_assert_nothing_moved("a round trip")


func test_a_trade_is_whole_or_not_at_all() -> void:
	assert_ne(_buy(31), "", "30 m3 of hold")
	assert_ne(_buy(51), "", "50 in stock")
	assert_ne(_sell(1), "", "none aboard")
	assert_ne(_buy(0), "")
	assert_ne(_buy(-5), "", "a negative buy is no sale")
	assert_ne(_buy(9_000_000_000_000_000_000), "", "and a huge one costs the server nothing")
	assert_ne(_buy(1, &"b5:foodstuffs"), "", "not traded here")
	assert_ne(_buy(1, &"b5:no_such_good"), "", "no such good")
	_assert_nothing_moved("refused")


func test_nobody_pays_more_than_they_have() -> void:
	var ledger := galaxy.state.economy.ledger
	ledger.transfer(_wallet(), market.fund(), 995, "test")
	assert_ne(_buy(1), "", "5 credits left")
	assert_eq(_cargo().units(&"b5:water"), 0)
	ledger.transfer(market.fund(), _wallet(), market.fund().balance, "test")
	_load(1)
	assert_ne(_sell(1), "", "the station has nothing to pay with")
	assert_eq(_cargo().units(&"b5:water"), 1)


func test_a_station_stops_buying_at_its_target() -> void:
	market.hold.add(&"b5:water", 50)
	_load(1)
	assert_ne(_sell(1), "")
	assert_eq(_cargo().units(&"b5:water"), 1)


func test_a_price_that_moved_against_the_trader_is_refused() -> void:
	# What their screen showed; another trader got there first.
	var shown := market.quote_buy(&"b5:water", 5)
	market.hold.remove(&"b5:water", 20)
	assert_ne(market.trade(pilot, &"b5:water", 5, false, shown), "")
	assert_eq(_cargo().units(&"b5:water"), 0)
	_load(5)
	shown = market.quote_sell(&"b5:water", 5)
	market.hold.add(&"b5:water", 20)
	assert_ne(market.trade(pilot, &"b5:water", 5, true, shown), "")
	assert_eq(_cargo().units(&"b5:water"), 5)


func test_only_a_docked_ship_trades() -> void:
	ship.docking.depart()
	assert_ne(_buy(1), "", "leaving")
	ship.docking._station_id = 0
	assert_ne(_buy(1), "", "not docked")
	_assert_nothing_moved("not docked")


func test_only_the_ships_pilot_trades_its_cargo() -> void:
	var passenger := _aboard(ship, 8)
	assert_ne(market.trade(passenger, &"b5:water", 1, false, 1_000_000), "", "aboard, not at the helm")
	var elsewhere := _aboard(station, 9)
	assert_ne(market.trade(elsewhere, &"b5:water", 1, false, 1_000_000), "", "at the station")
	assert_ne(market.trade(null, &"b5:water", 1, false, 1_000_000), "", "no character")
	_assert_nothing_moved("not the pilot")


func test_a_hostile_faction_is_refused() -> void:
	var raiders := galaxy.factions.create("Raiders")
	galaxy.factions.set_score(raiders, ea, -30)
	ship.faction_id = raiders.faction_id
	assert_string_contains(_buy(1), "hostile")
	_assert_nothing_moved("hostile")
	galaxy.factions.clear_scores()
	assert_eq(_buy(1), "", "neutral is welcome")


func test_the_request_takes_its_sender_from_the_connection() -> void:
	# The host asks itself: sender_character finds the player by its peer.
	assert_eq(market.request_trade.get_argument_count(), 6, "no ID of who asks among them (the last: a stored ship's)")
	market.request_trade(&"b5:water", 1, false, 1_000_000, false, 0)
	_assert_nothing_moved("this machine's peer plays nobody")
	var players: Players = galaxy.get_node("Players")
	players.register_player("Trader", "secret", multiplayer.get_unique_id())
	pilot._player_pilot_id = players.get_node("Trader").player_id
	var ledger := galaxy.state.economy.ledger
	ledger.mint(_wallet(), 100, "test")
	market.request_trade(&"b5:water", 1, false, 1_000_000, false, 0)
	assert_eq(_cargo().units(&"b5:water"), 1, "now it does")


func test_a_faction_budget_pays_by_its_spending_rules() -> void:
	var economy := galaxy.state.economy
	var treasury := economy.treasury(ea)
	economy.ledger.mint(treasury, 1000, "test")
	var pay := func(count: int) -> String:
		return market.trade(pilot, &"b5:water", count, false, 1_000_000, true)
	assert_ne(pay.call(1), "", "no limit set: only the leader buys cargo with it")
	economy.set_trade_terms(ea, 10, 25, 70)
	assert_eq(pay.call(2), "")
	assert_eq(_wallet().balance, 1000, "not from their own pocket")
	assert_lt(treasury.balance, 1000)
	assert_string_contains(pay.call(10), "over the 70 of Earth Alliance's money")
	assert_eq(economy.pending(ea).size(), 0, "and no request waits")
	assert_eq(pay.call(2), "")
	assert_ne(pay.call(2), "", "over the limit with what is aboard")
	assert_eq(_cargo().units(&"b5:water"), 4)
	var before := treasury.balance
	assert_eq(market.trade(pilot, &"b5:water", 4, true, 0, true), "")
	assert_gt(treasury.balance, before, "what is sold for the faction pays the faction")


func test_what_a_member_may_still_spend() -> void:
	var economy := galaxy.state.economy
	economy.ledger.mint(economy.treasury(ea), 1000, "test")
	assert_eq(economy.budget_left(pilot), -1, "no right to spend it")
	economy.set_spending_rules(ea, 0, 60, 40)
	assert_eq(economy.budget_left(pilot), 40, "at once")
	economy.spend(pilot, market.fund(), 35, "test")
	assert_eq(economy.budget_left(pilot), 25, "this period")
	ea.leader_id = pilot.pilot_id
	assert_eq(economy.budget_left(pilot), 965, "a leader: all of it")


func test_it_opens_with_targets_and_stock() -> void:
	var made := SpaceObject.new()
	var hold := CargoHold.new()
	hold.capacity_m3 = 100.0
	made.add_child(hold)
	var shop := Market.new()
	made.add_child(shop)
	add_child_autofree(made)
	shop.open({&"b5:water": 50}, {&"b5:water": 20})
	assert_eq(shop.offers(), {&"b5:water": [14, 20, 30, 50, 20]})


func test_clients_show_what_the_server_sent() -> void:
	var there := Market.new()
	add_child_autofree(there)
	assert_eq(there.offers(), {})
	there.apply_state({&"b5:water": [13, 50, 50, 100, 50]})
	assert_eq(there.offers(), {&"b5:water": [13, 50, 50, 100, 50]})
	# It works out totals itself, the same as the server's.
	assert_eq(there.price(&"b5:water"), market.price(&"b5:water"))
	assert_eq(there.quote_buy(&"b5:water", 10), market.quote_buy(&"b5:water", 10))
	assert_eq(there.quote_sell(&"b5:water", 10), market.quote_sell(&"b5:water", 10))
	assert_eq(there.sells_up_to(&"b5:water"), 50)
	assert_eq(there.buys_up_to(&"b5:foodstuffs"), 0)


func _dock_again() -> void:
	ship.docking._station_id = 0
	ship.docking._holding = false
	ship.freeze = false
	var dock: CapitalDock = station.get_node("CapitalDock")
	station.deck.request_dock(ship)
	station.deck.update(1)
	var facing := Basis(dock.global_basis.orthonormalized().y, PI) * dock.global_basis.orthonormalized()
	var port := ship.global_transform.affine_inverse() * ship.docking.global_position
	ship.place(Transform3D(facing, dock.global_position + dock.out() * 5.0 - facing * port))
	ship.linear_velocity = station.motion_velocity()
	assert_eq(DockingPolicy.try_dock(station, ship, station.deck.cleared_lane(ship)), "", "docks")


func test_docking_charges_its_fee_into_the_operating_fund() -> void:
	market.docking_fee = 25
	_dock_again()
	assert_eq(_wallet().balance, 975)
	assert_eq(market.fund().balance, 1025)
	galaxy.state.economy.ledger.transfer(_wallet(), market.fund(), 965, "test")
	_dock_again()
	assert_eq(_wallet().balance, 0, "a poor trader pays what they have, and still docks")
	assert_true(ship.is_docked())


func test_a_ship_with_no_hold_docks_free() -> void:
	market.docking_fee = 25
	_cargo().capacity_m3 = 0.0  # As if its scene gave it no hold.
	_dock_again()
	assert_eq(_wallet().balance, 1000)


# Goods contracts (economy slice 6a, #34) ---------------------------------------

## A contract for water at this station, 3 credits a unit over the price.
func _contract(units: int) -> Objective:
	return galaxy.state.objectives.post_delivery(0, ea.faction_id, station.ship_id, &"b5:water", units, 3,
			market.fund(), "Deliver water", 9000)


func test_selling_what_a_contract_wants_pays_its_reward_too() -> void:
	var contract := _contract(10)
	var worth := market.quote_sell(&"b5:water", 15)
	_load(15, worth + 30)
	assert_eq(_sell(15), "")
	assert_eq(_wallet().balance, 1000 + worth + 30, "the reward for the 10 it wanted")
	assert_true(contract.is_closed())


func test_selling_for_the_faction_pays_the_faction_the_reward() -> void:
	_contract(10)
	var worth := market.quote_sell(&"b5:water", 10)
	_cargo().put(CargoPayers.faction_payer(pilot).with(&"b5:water", 10, worth + 30))
	assert_eq(market.trade(pilot, &"b5:water", 10, true, 0, true), "")
	assert_eq(_wallet().balance, 1000)
	assert_eq(galaxy.state.economy.treasury(ea).balance, worth + 30)


func test_a_station_does_not_sell_what_it_has_a_contract_for() -> void:
	# Else one load sold, bought back and sold again would earn the whole reward.
	var contract := _contract(10)
	assert_eq(market.sells_up_to(&"b5:water"), 0)
	assert_eq(market.offers()[&"b5:water"][4], 0, "clients are told")
	assert_ne(_buy(5), "")
	_assert_nothing_moved_but_escrow(30)
	galaxy.state.objectives.cancel(contract.id)
	assert_eq(_buy(5), "")


func _assert_nothing_moved_but_escrow(held: int) -> void:
	assert_eq(_wallet().balance, 1000)
	assert_eq(market.fund().balance, 1000 - held)
	assert_eq(market.hold.units(&"b5:water"), 50)


func test_a_contract_can_be_filled_past_the_stations_target() -> void:
	var contract := _contract(70)  # The target is only 50 more.
	_load(30, 1000)
	assert_eq(market.buys_up_to(&"b5:water"), 70)
	assert_eq(_sell(30), "")
	market.hold.add(&"b5:water", 20)  # Its planet sends some: at the target.
	assert_eq(market.buys_up_to(&"b5:water"), 40, "all the contract still wants")
	_load(30, 1000)
	assert_eq(_sell(30), "")
	assert_eq(contract.units_left(), 10)
