extends GutTest
## Cargo remembers who paid for it, and factions share the profit (#97; owner, 2026-12-27
## and 28): whoever paid is paid; own money, 10% of the profit to the faction; its money,
## 25% to whoever sells. One press of Sell is one sale. documentation/trading_shares.md.

const WATER := &"b5:water"
const FOOD := &"b5:foodstuffs"
const SHUTTLE := &"b5:ea_shuttle_cargo"

var galaxy: Galaxy
var system: System
var economy: Economy
var ea: Faction
var b5: Ship
var market: Market
var ann: Character
var bob: Character
var craft: ObjectRecord


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	economy = galaxy.state.economy
	ea = galaxy.factions.create("Earth Alliance", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	galaxy.zones.add_system(system)
	b5 = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	system.add_station(b5)
	b5.faction_id = ea.faction_id
	market = b5.get_component(Market) as Market
	market.open({WATER: 1000, FOOD: 1000} as Dictionary[StringName, int],
			{WATER: 500, FOOD: 500} as Dictionary[StringName, int])
	economy.ledger.mint(market.fund(), 1_000_000, "test")
	economy.ledger.mint(economy.treasury(ea), 100_000, "test")
	economy.set_trade_terms(ea, 10, 25, 5000)
	ann = _player("Ann", 1)
	bob = _player("Bob", 43)
	economy.ledger.mint(_wallet(ann), 10_000, "test")
	craft = _stow()


## A cargo shuttle docked and kept here: the station's side's, or [param owner]'s own.
func _stow(owner: Character = null) -> ObjectRecord:
	var ship: Ship = Content.instantiate(SHUTTLE)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = ea.faction_id
	if owner:
		ship.ownership = ShipOwnership.for_owner(owner)
	assert_true(DockingPolicy.bring_aboard(b5, ship))
	for hangar in ShipStorage.all_of(b5):
		for r in hangar.stored():
			if r.object_id == ship.ship_id:
				return r
	return null


func _player(title: String, peer: int, side: Faction = null) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(title, "pw", peer)
	return b5.get_node("CrewMultiplayerSpawner").spawn(Character.pilot_data(title, (side if side else ea).faction_id,
			peer, galaxy.ids.next_pilot(), players.find_player_by_netid(peer).player_id))


func _wallet(who: Character) -> Account:
	return economy.wallet_of(who)


func _treasury() -> int:
	return economy.treasury(ea).balance


func _load(lot: CargoLot, into := craft) -> void:
	var hold := StoredHold.hold_of(into, CargoPayers.owner_by(StoredHold.ownership_of(b5, into), galaxy))
	var count := lot.units
	assert_eq(hold.put(lot), count, "loaded")
	StoredHold.write_back(into, hold)


func _own(count: int, paid: int, who := ann, good := WATER) -> CargoLot:
	return CargoPayers.wallet_payer(who).with(good, count, paid)


func _factions(count: int, paid: int, who := ann, good := WATER) -> CargoLot:
	return CargoPayers.faction_payer(who).with(good, count, paid)


func _sell(who: Character, count: int, for_faction := false, good := WATER) -> String:
	return market.trade(who, good, count, true, 0, for_faction, craft.object_id)


func _buy(who: Character, count: int, for_faction := false, good := WATER) -> String:
	return market.trade(who, good, count, false, 1_000_000, for_faction, craft.object_id)


## All the credits in the accounts here: sales and shares only move them.
func _all_money() -> int:
	return market.fund().balance + _treasury() + _wallet(ann).balance + _wallet(bob).balance


# Who is paid -------------------------------------------------------------------

func test_own_money_pays_the_faction_a_tenth_of_the_profit() -> void:
	var worth := market.quote_sell(WATER, 50)
	_load(_own(50, worth - 100))
	var before := [_wallet(ann).balance, _treasury(), _all_money()]
	assert_eq(_sell(ann, 50), "")
	assert_eq(_wallet(ann).balance, before[0] + worth - 10)
	assert_eq(_treasury(), before[1] + 10)
	assert_eq(_all_money(), before[2])


func test_faction_money_pays_the_seller_a_quarter_of_the_profit() -> void:
	var worth := market.quote_sell(WATER, 50)
	_load(_factions(50, worth - 100, ann))
	var before := [_wallet(bob).balance, _treasury(), _all_money()]
	assert_eq(_sell(bob, 50, true), "", "whoever of them sells it")
	assert_eq(_treasury(), before[1] + worth - 25)
	assert_eq(_wallet(bob).balance, before[0] + 25)
	assert_eq(_all_money(), before[2])


func test_a_loss_shares_nothing() -> void:
	var worth := market.quote_sell(WATER, 50)
	_load(_own(50, worth + 100))
	var before := _treasury()
	assert_eq(_sell(ann, 50), "")
	assert_eq(_treasury(), before)
	worth = market.quote_sell(FOOD, 50)
	_load(_factions(50, worth + 100, ann, FOOD))
	var mine := _wallet(ann).balance
	assert_eq(_sell(ann, 50, true, FOOD), "")
	assert_eq(_treasury(), before + worth)
	assert_eq(_wallet(ann).balance, mine)


func test_the_factions_cargo_is_not_sold_into_a_wallet() -> void:
	_load(_factions(50, 500))
	var before := _all_money()
	assert_eq(_sell(ann, 50), "only 0 of the 50 aboard are yours to sell this way")
	_load(_own(10, 100, ann))
	assert_eq(_sell(ann, 11), "only 10 of the 60 aboard are yours to sell this way")
	assert_ne(_sell(ann, 51, true), "", "nor their own as the faction's")
	assert_ne(_sell(bob, 1), "", "nor another player's")
	assert_eq(_all_money(), before)
	assert_eq(_sell(ann, 10), "")
	assert_eq(_sell(bob, 50, true), "")


func test_another_side_sells_neither() -> void:
	var traders := galaxy.factions.create("Traders", true)
	var eve := _player("Eve", 44, traders)
	_load(_factions(50, 500))
	var hold := StoredHold.hold_of(craft)
	assert_eq([Purse.whose(hold, eve).yours, Purse.whose(hold, eve).factions], [{}, {}])
	assert_eq([Purse.whose(hold, bob).yours, Purse.whose(hold, bob).factions], [{}, {WATER: 50}])
	hold.free()


func test_selling_one_at_a_time_never_pays_a_smaller_share() -> void:
	# A flat price, so only the splitting differs.
	economy.ledger.mint(_wallet(bob), 1000, "test")
	var a := _wallet(ann)
	var before := _treasury()
	for i in 100:
		economy.pay_share(a, ea, 3)
	assert_eq(_treasury() - before, 30, "as one sale of 300")
	before = _treasury()
	for i in 7:
		economy.pay_cut(economy.treasury(ea), ea, a, 3)
	assert_eq(before - _treasury(), 5, "21 x 25% = 5.25, the rest carried")
	var copy := Economy.from_data(economy.to_data())
	assert_eq(copy._cut_owed, economy._cut_owed, "saved too")


func test_two_purchases_have_one_average_price() -> void:
	_load(_own(10, 100))
	_load(_own(10, 201))
	var hold := StoredHold.hold_of(craft)
	var out := hold.take(WATER, 10, func(_l: CargoLot) -> bool: return true)
	assert_eq([out.size(), out[0].paid], [1, 150])
	out = hold.take(WATER, 10, func(_l: CargoLot) -> bool: return true)
	assert_eq(out[0].paid, 151, "no credit of the cost is lost")
	hold.free()


func test_a_contracts_reward_counts_in_the_profit() -> void:
	var contract := galaxy.state.objectives.post_delivery(0, ea.faction_id, b5.ship_id, WATER, 10, 10, market.fund(),
			"Deliver water", 9000)
	assert_not_null(contract)
	var worth := market.quote_sell(WATER, 10)
	_load(_own(10, worth))
	var before := [_wallet(ann).balance, _treasury()]
	assert_eq(_sell(ann, 10), "")
	assert_eq(_wallet(ann).balance, before[0] + worth + 90)
	assert_eq(_treasury(), before[1] + 10)


func test_buying_and_selling_back_shares_nothing() -> void:
	var before := [_wallet(ann).balance, _treasury()]
	assert_eq(_buy(ann, 30), "")
	assert_eq(_buy(bob, 30, true), "")
	assert_eq(_sell(ann, 30, true), "")
	assert_eq(_sell(ann, 30), "")
	assert_eq(_treasury() + _wallet(ann).balance, before[0] + before[1])


# The limit on faction money ------------------------------------------------------

func test_cargo_counts_against_its_buyers_limit_until_it_is_sold() -> void:
	economy.set_trade_terms(ea, 10, 25, 1000)
	assert_eq(economy.cargo_budget_left(ann), 1000)
	var cost := market.quote_buy(WATER, 40)
	assert_eq(_buy(ann, 40, true), "")
	assert_eq(economy.cargo_budget_left(ann), 1000 - cost)
	assert_eq(economy.cargo_budget_left(bob), 1000, "each has their own")
	assert_string_contains(_buy(ann, 400, true), "over the 1000 of Earth Alliance's money")
	assert_eq(_sell(bob, 40, true), "")
	assert_eq(economy.cargo_budget_left(ann), 1000, "sold by another member")


func test_the_seller_sells_what_they_bought_first() -> void:
	economy.set_trade_terms(ea, 10, 25, 1000)
	assert_eq(_buy(ann, 20, true), "")
	assert_eq(_buy(bob, 20, true), "")
	assert_eq(_sell(bob, 20, true), "")
	assert_eq(economy.cargo_budget_left(bob), 1000)
	assert_lt(economy.cargo_budget_left(ann), 1000)


func test_lost_cargo_frees_the_limit_at_the_next_hour() -> void:
	assert_eq(_buy(ann, 40, true), "")
	var tied := economy.tied_up_by(ann)
	economy.run_period(galaxy.factions, CargoPayers.tied_up(galaxy))
	assert_eq(economy.tied_up_by(ann), tied, "still in the hangar")
	craft.cargo = null
	assert_eq(economy.tied_up_by(ann), tied)
	economy.run_period(galaxy.factions, CargoPayers.tied_up(galaxy))
	assert_eq(economy.tied_up_by(ann), 0)


func test_other_spending_does_not_use_the_cargo_limit() -> void:
	economy.set_spending_rules(ea, 0, 100, 50)
	assert_eq(economy.spend(ann, market.fund(), 50, "test"), Economy.Spend.SPENT)
	assert_eq(economy.cargo_budget_left(ann), 5000)
	assert_eq(_buy(ann, 40, true), "", "past the allowance other things have")


# Changing hands ------------------------------------------------------------------

func test_old_cargo_is_the_ships_owners_at_the_normal_price() -> void:
	var mine := _stow(ann)
	mine.cargo = ObjectRecord.Cargo.new()
	mine.cargo.units = {WATER: 10} as Dictionary[StringName, int]
	var hold := StoredHold.hold_of(mine, CargoPayers.owner_by(StoredHold.ownership_of(b5, mine), galaxy))
	assert_eq(Purse.whose(hold, ann).yours, {WATER: 10})
	var lot := hold.take(WATER, 10)[0]
	assert_eq(lot.paid, 10 * Content.registry.good(WATER).base_price)
	hold.free()


func test_somebody_elses_cargo_is_sold_when_the_ship_is_taken() -> void:
	var worth := market.quote_sell(WATER, 50)
	_load(_own(50, worth - 100))
	var before := [_wallet(ann).balance, _treasury()]
	CargoPayers.clear_for(b5, craft, bob)
	assert_eq(craft.cargo.units, {} as Dictionary[StringName, int])
	assert_eq(_wallet(ann).balance, before[0] + worth - 10)
	assert_eq(_treasury(), before[1] + 10)


func test_what_the_station_wont_buy_becomes_the_owners() -> void:
	market.hold.add(WATER, 500)  # At its target.
	_load(_own(50, 700))
	CargoPayers.clear_for(b5, craft, ann)
	assert_eq(craft.cargo.lots[0].payer, CargoLot.Payer.PLAYER, "her own goes with her")
	CargoPayers.clear_for(b5, craft, bob)
	var lot := craft.cargo.lots[0]
	assert_true(lot.paid_by(CargoPayers.owner_by(StoredHold.ownership_of(b5, craft), galaxy)))
	assert_eq([lot.units, lot.paid, lot.buyer_id], [50, 700, 0])


func test_an_npc_leaves_the_factions_cargo_too() -> void:
	# Its station's run could never sell it, and it would fill the hold for good.
	craft.ownership = ShipOwnership.for_faction(ea.faction_id, b5.ship_id)  # Station stock.
	_load(_factions(50, 100))
	var npc := b5.spawn_crew(Character.pilot_data("Lt Calder", ea.faction_id, 1, galaxy.ids.next_pilot()))
	var before := _treasury()
	CargoPayers.clear_for(b5, craft, npc)
	assert_eq(craft.cargo.units, {} as Dictionary[StringName, int])
	assert_gt(_treasury(), before, "the faction is paid")


func test_buying_a_ship_from_stock_pays_whoever_left_cargo_in_it() -> void:
	for hangar in ShipStorage.all_of(b5):
		hangar.stored().assign(hangar.stored().filter(func(r: ObjectRecord) -> bool:
				return r == craft or r.content_id != SHUTTLE))
	craft.ownership = ShipOwnership.for_faction(ea.faction_id, b5.ship_id)
	b5.keep_in_stock = {} as Dictionary[StringName, int]
	economy.ledger.mint(_wallet(bob), 1_000_000, "test")
	_load(_own(50, 100))
	var before := _wallet(ann).balance
	assert_eq(ShipSales.buy(b5, bob, SHUTTLE, false), "")
	assert_true(craft.ownership.owned_by(bob))
	assert_gt(_wallet(ann).balance, before)
	assert_eq(craft.cargo.units, {} as Dictionary[StringName, int])
	market.hold.add(WATER, 500)  # At its target: it buys no more.
	var other := _stow()
	other.ownership = ShipOwnership.for_faction(ea.faction_id, b5.ship_id)
	b5.cargo.capacity_m3 = b5.cargo.used_m3()  # Nor has it room to store any.
	_load(_own(50, 100), other)
	assert_eq(ShipSales.buy(b5, bob, SHUTTLE, false), "")
	assert_true(other.cargo.lots.all(func(l: CargoLot) -> bool: return CargoPayers.is_own(l, bob)), "none is stuck aboard")


func test_nobodys_cargo_is_taken_without_pay() -> void:
	_load(CargoLot.of(CargoLot.Payer.FACTION, 0).with(WATER, 10, 0))
	var before := _all_money()
	CargoPayers.clear_for(b5, craft, bob)
	assert_eq(_all_money(), before)
	assert_eq(market.stock(WATER), 510)


func test_a_ship_is_not_sold_with_cargo_the_station_wont_buy() -> void:
	var mine := _stow(ann)
	market.hold.add(WATER, 500)
	_load(_own(50, 700), mine)
	var before := _all_money()
	assert_string_contains(ShipSales.sell(b5, ann, mine.object_id), "sell its cargo first: 50 Water aboard")
	assert_eq(_all_money(), before)
	market.hold.remove(WATER, 500)
	var price := ShipSales.sell_price(mine)
	assert_eq(ShipSales.sell(b5, ann, mine.object_id), "")
	assert_true(mine.cargo.lots.is_empty() and mine.cargo.units.is_empty(), "the station has it")
	assert_eq(_all_money(), before, "only moved")
	assert_gt(_wallet(ann).balance, 10_000 + price, "for the cargo too")


func test_dumped_cargo_is_its_payers_or_free_loot() -> void:
	var ship: Ship = Content.instantiate(SHUTTLE)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = ea.faction_id
	var pilot := ship.spawn_crew(Character.pilot_data("Cat", ea.faction_id, 1, galaxy.ids.next_pilot()))
	pilot._player_pilot_id = 9
	for console in ship.get_node("Consoles").get_children():
		if console is Console and console.get_capability(HelmCapability):
			console.occupy(pilot)
			break
	var container: SpaceObject = Content.instantiate(&"b5:cargo_container")
	system.add_object(container)
	container.cargo.put(_factions(10, 100))
	container.cargo.put(_own(20, 200, ann))
	container.cargo.put(_own(5, 50, pilot, FOOD))
	(container.get_component(DumpedCargo) as DumpedCargo).pick_up(ship)
	var got := {}
	for lot in ship.cargo.lots():
		got["%s %d %d" % [lot.good_id, lot.payer, lot.payer_id]] = [lot.units, lot.paid]
	assert_eq(got, {
		"b5:water %d %d" % [CargoLot.Payer.FACTION, ea.faction_id]: [10, 100],
		"b5:water %d 9" % CargoLot.Payer.PLAYER: [20, 0],
		"b5:foodstuffs %d 9" % CargoLot.Payer.PLAYER: [5, 50],
	})


func test_supplies_use_up_the_owners_cargo_first() -> void:
	var hold := b5.cargo
	hold.remove(WATER, 490)
	hold.put(_own(10, 100))
	assert_eq(hold.remove(WATER, 15), 15)
	assert_eq(hold.units_of(WATER, func(lot: CargoLot) -> bool: return CargoPayers.is_own(lot, ann)), 5)


func test_an_npc_run_sells_only_what_its_side_paid_for() -> void:
	var payer := CargoPayers.payer_with(economy.treasury(ea))
	_load(_own(10, 100))
	_load(payer.with(WATER, 20, 200))
	assert_eq(market.count_to_sell(craft, WATER, 0, payer), 20)
	assert_eq(craft.cargo.units_for(WATER, payer), 20)
	assert_ne(market.trade_from(economy.treasury(ea), ea, "Run", craft, WATER, 25, true), "")
	var worth := market.quote_sell(WATER, 20)
	var before := [_treasury(), _wallet(ann).balance]
	assert_eq(market.trade_from(economy.treasury(ea), ea, "Run", craft, WATER, 20, true), "")
	assert_eq([_treasury(), _wallet(ann).balance], [before[0] + worth, before[1]], "nobody takes a cut")
	assert_eq(craft.cargo.units, {WATER: 10} as Dictionary[StringName, int], "Ann's is still aboard")


# The money the shares move ------------------------------------------------------------

func test_no_credit_is_made_or_lost_by_a_thousand_odd_trades() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 97
	var before := _all_money()
	var done := {"bought": 0, "sold": 0}
	for i in 1000:
		var who := ann if rng.randf() < 0.5 else bob
		var good: StringName = WATER if rng.randf() < 0.5 else FOOD
		market.hold.set_target(good, rng.randi_range(400, 1600))  # The price moves.
		var count := rng.randi_range(1, 37)
		if rng.randf() < 0.5:
			done.bought += int(_buy(who, count, rng.randf() < 0.5, good) == "")
		else:
			done.sold += int(_sell(who, count, rng.randf() < 0.5, good) == "")
	assert_gt(mini(done.bought, done.sold), 50, "enough of both: %s" % done)
	assert_eq(_all_money(), before)
	assert_eq(craft.cargo.units.get(WATER, 0) + market.stock(WATER), 500)
	assert_eq(craft.cargo.units.get(FOOD, 0) + market.stock(FOOD), 500)
	assert_eq(CargoPayers.tied_up(galaxy).get(economy.tied_key(ea.faction_id, ann.get_player_id()), 0),
			economy.tied_up_by(ann), "the limit counts just what is aboard")


# What the trade screen says a sale will bring (#96: SaleQuote) -------------------

## Ann's or Bob's client's view of selling [param count], from what the server tells it.
func _quote(who: Character, count: int, for_faction := false, good := WATER) -> Dictionary:
	var row := StoredHold.rows_for(who).filter(func(r: Dictionary) -> bool: return r.id == craft.object_id)[0] as Dictionary
	var terms := economy.trade_terms(who.faction)
	return SaleQuote.of(market, good, count, row.lots["factions" if for_faction else "yours"].get(good, []),
			for_faction, terms.share, terms.cut, func(n: int) -> int:
				return galaxy.state.objectives.reward_for(b5.ship_id, good, n, who.faction, galaxy.factions))


func _check(who: Character, count: int, for_faction := false, good := WATER) -> Dictionary:
	var said := _quote(who, count, for_faction, good)
	var before := [_wallet(who).balance, _treasury()]
	assert_eq(_sell(who, count, for_faction, good), "")
	assert_eq(_wallet(who).balance - before[0], said.get, "what they get")
	if not for_faction:
		assert_eq(_treasury() - before[1], said.taken, "what their faction takes")
	return said


func test_a_quote_for_own_cargo() -> void:
	var worth := market.quote_sell(WATER, 50)
	_load(_own(50, worth - 100))
	assert_eq(_check(ann, 50), {"sale": worth, "reward": 0, "paid": worth - 100, "profit": 100,
			"taken": 10, "get": worth - 10})


func test_a_quote_for_part_of_a_load_costs_its_part() -> void:
	_load(_own(50, 101))
	assert_eq(_check(ann, 20).paid, 40, "rounded down, as the hold does")


func test_a_quote_at_a_loss() -> void:
	var worth := market.quote_sell(WATER, 50)
	_load(_own(50, worth + 30))
	var said := _check(ann, 50)
	assert_eq([said.profit, said.taken, said.get], [-30, 0, worth])


func test_faction_cargo_of_two_payers() -> void:
	_load(_factions(20, 10, bob))
	_load(_factions(20, 50, ann))
	_load(CargoLot.of(CargoLot.Payer.STATION, b5.ship_id).with(WATER, 20, 0))
	var said := _check(ann, 60, true)
	assert_gt(said.get, 0)
	assert_lt(said.get, said.profit / 4, "nothing for the station's own goods brought back")


func test_unlisted_cargo_is_its_owners_at_the_normal_price() -> void:
	craft = _stow(ann)
	craft.cargo = ObjectRecord.Cargo.new()
	craft.cargo.units = {WATER: 7} as Dictionary[StringName, int]
	assert_eq(_check(ann, 7).paid, 70)


func test_a_contracts_reward_counts() -> void:
	_load(_own(50, 100))
	var board := galaxy.state.objectives
	assert_not_null(board.post_delivery(0, ea.faction_id, b5.ship_id, WATER, 30, 5, economy.treasury(ea), "Water", 0))
	var said := _check_reward(50)
	assert_eq(said.reward, 150, "30 wanted, at 5 each")


func _check_reward(count: int) -> Dictionary:
	var said := _quote(ann, count)
	var before := _wallet(ann).balance
	assert_eq(_sell(ann, count), "")
	assert_eq(_wallet(ann).balance - before, said.get)
	return said


func test_no_quote_without_the_cost() -> void:
	assert_eq(SaleQuote.of(market, WATER, 5, [], false, 10, 25, Callable()), {}, "a server from before #96")
	assert_eq(SaleQuote.of(market, WATER, 0, [], false, 10, 25, Callable()), {})


func test_asking_changes_no_hold() -> void:
	craft = _stow(ann)
	craft.cargo = ObjectRecord.Cargo.new()
	craft.cargo.units = {WATER: 7} as Dictionary[StringName, int]
	_quote(ann, 7)
	assert_true(craft.cargo.lots.is_empty())
