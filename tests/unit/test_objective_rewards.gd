extends GutTest
## Rewarded objectives (economy slice 6a, #34): the reward is held in escrow
## from the moment it is posted, paid out when earned and refunded when not.
## Money is only ever moved, so every test's credits must add up at the end.

const PILOT_A := 11
const PILOT_B := 12
const STATION := 5
const WATER := &"b5:water"

var world: WorldState
var board: ObjectiveBoard
var ledger: Ledger
var ea: Faction
var b5: Faction
var narn: Faction
var fund: Account
var seller: Account


func before_each() -> void:
	world = WorldState.new()
	board = world.objectives
	ledger = world.economy.ledger
	ea = world.factions.create("Earth Alliance")
	b5 = world.factions.create("Babylon 5", false, false, ea)
	narn = world.factions.create("Narn Regime")
	fund = ledger.account(Account.Owner.STATION, STATION, Account.FUND_OPERATING)
	ledger.mint(fund, 1000, "test")
	seller = ledger.account(Account.Owner.PLAYER, 1)


func after_each() -> void:
	var total := 0
	for a: Dictionary in ledger.to_data().accounts:
		total += a.balance
	assert_eq(total, 1000, "no credits made or lost")


func _bounty(reward := 100, slots := 2) -> Objective:
	return board.post_rewarded(Objective.Type.DESTROY, 0, b5.faction_id, slots, {}, "Clear the raiders", fund, reward)


func _contract(units := 50, per_unit := 4, expires_tick := 9000) -> Objective:
	return board.post_delivery(0, b5.faction_id, STATION, WATER, units, per_unit, fund, "Deliver water", expires_tick)


func _pilot_money(pilot_id: int) -> int:
	return ledger.account(Account.Owner.CHARACTER, pilot_id).balance


func _escrows() -> int:
	return ledger.to_data().accounts.filter(
			func(a: Dictionary) -> bool: return a.owner_kind == Account.Owner.ESCROW).size()


func test_posting_holds_the_whole_reward() -> void:
	var o := _bounty()
	assert_eq(fund.balance, 900, "the poster can't spend it any more")
	assert_eq(ledger.account(Account.Owner.ESCROW, o.id).balance, 100)
	_contract(50, 4)
	assert_eq(fund.balance, 700, "50 units at 4 each")


func test_a_reward_the_payer_cannot_cover_is_not_posted() -> void:
	assert_null(_bounty(1001))
	assert_null(_contract(1001, 1))
	assert_null(_bounty(0), "no reward: an ordinary posting")
	assert_eq(board.size(), 0)
	assert_eq(fund.balance, 1000)
	assert_eq(_escrows(), 0)


func test_completing_pays_everyone_who_claimed_it() -> void:
	var o := _bounty(101)
	board.claim(o.id, PILOT_A, b5, world.factions)
	board.claim(o.id, PILOT_B, b5, world.factions)
	board.complete(o.id)
	assert_eq(_pilot_money(PILOT_A), 51, "the odd credit to the first who claimed")
	assert_eq(_pilot_money(PILOT_B), 50)
	assert_eq(_escrows(), 0, "its account is closed")


func test_a_player_is_paid_into_their_own_wallet() -> void:
	var c: Character = autofree(Character.new())
	c.pilot_id = PILOT_A
	c._player_pilot_id = 1
	world.find_pilot = func(id: int) -> Character: return c if id == PILOT_A else null
	var o := _bounty(100, 1)
	board.claim(o.id, PILOT_A, b5, world.factions)
	board.complete(o.id)
	assert_eq(seller.balance, 100)


func test_a_dead_claimants_share_goes_to_the_others() -> void:
	var c: Character = autofree(Character.new())
	c.pilot_id = PILOT_B
	c._player_pilot_id = 1
	world.find_pilot = func(id: int) -> Character: return c if id == PILOT_B else null
	var o := _bounty()
	board.claim(o.id, PILOT_A, b5, world.factions)
	board.claim(o.id, PILOT_B, b5, world.factions)
	board.complete(o.id)
	assert_eq(seller.balance, 100)
	var lost := _bounty()
	board.claim(lost.id, PILOT_A, b5, world.factions)
	board.complete(lost.id)
	assert_eq(fund.balance, 900, "nobody left to pay: back to the payer")


func test_cancelling_or_completing_unclaimed_refunds() -> void:
	board.cancel(_bounty().id)
	board.complete(_bounty().id)
	assert_eq(fund.balance, 1000)
	assert_eq(_escrows(), 0)


func test_expiry_refunds() -> void:
	var o := _contract(50, 4, 600)
	board.expire(599)
	assert_eq(fund.balance, 800)
	board.expire(600)
	assert_eq(o.state, Objective.State.EXPIRED)
	assert_eq(fund.balance, 1000)


func test_the_economy_tick_expires_objectives() -> void:
	var o := _contract(50, 4, 60)
	var tick: EconomyTick = autofree(EconomyTick.new(null))
	tick.world = world
	tick.period_ticks = 60
	tick.zones_of = func() -> Array[Node]: return []
	tick.online_characters = func() -> Array[Character]: return []
	tick.advance_to(1)
	tick.advance_to(59)
	assert_false(o.is_closed())
	tick.advance_to(60)
	assert_eq(o.state, Objective.State.EXPIRED)


func test_a_contract_pays_per_unit_as_they_arrive() -> void:
	var o := _contract(50, 4)
	assert_eq(board.deliver(STATION, WATER, 20, b5, world.factions, seller), 80)
	assert_eq(seller.balance, 80)
	assert_eq(o.delivered, 20)
	assert_false(o.is_closed())
	var other := ledger.account(Account.Owner.PLAYER, 2)
	assert_eq(board.deliver(STATION, WATER, 40, b5, world.factions, other), 120, "only the 30 still wanted")
	assert_eq(o.state, Objective.State.COMPLETED)
	assert_eq(fund.balance, 800)
	assert_eq(_escrows(), 0)


func test_a_part_filled_contract_refunds_only_what_is_left() -> void:
	var o := _contract(50, 4)
	board.deliver(STATION, WATER, 20, b5, world.factions, seller)
	board.cancel(o.id)
	assert_eq(fund.balance, 920)
	assert_eq(seller.balance, 80)


func test_only_its_good_station_and_side_count() -> void:
	_contract()
	assert_eq(board.deliver(STATION + 1, WATER, 5, b5, world.factions, seller), 0)
	assert_eq(board.deliver(STATION, &"b5:foodstuffs", 5, b5, world.factions, seller), 0)
	assert_eq(board.deliver(STATION, WATER, 5, narn, world.factions, seller), 0)
	assert_eq(board.deliver(STATION, WATER, 5, null, world.factions, seller), 0)


func test_two_contracts_for_one_good_fill_oldest_first() -> void:
	var first := _contract(10, 1)
	var second := _contract(10, 2)
	assert_eq(board.deliver(STATION, WATER, 15, b5, world.factions, seller), 20)
	assert_true(first.is_closed())
	assert_eq(second.delivered, 5)


func test_a_contract_takes_no_claims() -> void:
	var o := _contract()
	assert_ne(board.claim(o.id, PILOT_A, b5, world.factions), "", "anyone on its side may deliver")
	assert_has(board.open_for(b5, world.factions), o)


func test_mercenary_work_is_open_to_any_side_not_hostile() -> void:
	var o := board.post_rewarded(Objective.Type.DESTROY, 0, b5.faction_id, 1, {}, "Hunt raiders", fund, 100, true)
	assert_has(board.open_for(narn, world.factions), o)
	assert_has(board.open_for(ea, world.factions), o, "nor is a side above it left out")
	world.factions.set_score(narn, b5, -30)
	assert_does_not_have(board.open_for(narn, world.factions), o)
	assert_ne(board.claim(o.id, PILOT_A, narn, world.factions), "")


func test_a_reward_survives_the_trip_as_plain_data() -> void:
	var o := _contract()
	o.delivered = 3
	assert_eq(Objective.from_data(o.to_data()).to_data(), o.to_data())
