extends GutTest
## Economy (slice 1): wallets, faction treasuries and the rules for faction
## money. People come in as Characters, the way the server meets them; their
## money stays in accounts that outlive any one character.

const LADDER := ["Crewman", "Ensign", "Lieutenant", "Commander", "Captain"]

var economy: Economy
var factions: FactionRegistry
var ea: Faction
var b5: Faction


func before_each() -> void:
	economy = Economy.new()
	factions = FactionRegistry.new()
	ea = factions.create("Earth Alliance")
	ea.ranks = PackedStringArray(LADDER)
	b5 = factions.create("Babylon 5", true, true, ea)


## A character as spawning makes one: [param player_id] 0 for an NPC.
func _character(pilot_id: int, player_id := 0, faction: Faction = null, rank := 0) -> Character:
	var c: Character = autofree(Character.new())
	c.faction_registry = factions
	c.pilot_id = pilot_id
	c._player_pilot_id = player_id
	c.rank = rank
	if faction:
		faction.add_member(c)
	return c


## Babylon 5's audit as [param reader] gets it.
func _audit(from: Economy, reader: Character) -> Array:
	var got := []
	from.audit(reader, b5, func(rows: Array[Dictionary]) -> void: got.append(rows))
	await wait_process_frames(2)
	return got[0]


func test_a_players_wallet_outlives_their_character() -> void:
	var first_life := _character(10, 3)
	economy.ledger.mint(economy.wallet_of(first_life), 50, "found")
	var respawned := _character(11, 3)  # A new character (after dying) gets a new pilot ID.
	assert_eq(economy.wallet_of(respawned).balance, 50, "the same player, the same wallet")
	var npc := _character(3)
	assert_ne(economy.wallet_of(npc), economy.wallet_of(first_life),
			"NPC pilot 3 is not player 3")


func test_each_faction_child_factions_too_has_its_own_treasury() -> void:
	economy.ledger.mint(economy.treasury(ea), 1000, "start")
	assert_eq(economy.treasury(b5).balance, 0, "a child's treasury is not its parent's")


func test_a_solo_player_founds_a_one_member_faction() -> void:
	var sheridan := _character(20, 5)
	economy.ledger.mint(economy.wallet_of(sheridan), 200, "savings")
	var own := economy.found_faction(factions, sheridan, "White Star Fleet")
	assert_null(own.parent_faction, "a top-level faction")
	assert_eq(own.member_ids, [20] as Array[int])
	assert_true(own.led_by(sheridan))
	assert_eq(own.leader_player_id, 5, "the player, in every life")
	assert_eq(sheridan.faction_id, own.faction_id)
	assert_eq(economy.treasury(own).balance, 0, "an empty treasury of its own")
	assert_eq(economy.wallet_of(sheridan).balance, 200, "the wallet stays the player's")


func test_spending_faction_money_needs_the_rank() -> void:
	economy.ledger.mint(economy.treasury(b5), 1000, "start")
	economy.set_spending_rules(b5, 2, 500, 400)  # Lieutenants and up, 500 a period.
	var supplier := economy.ledger.account(Account.Owner.STATION, 1, Account.FUND_OPERATING)
	var ensign := _character(30, 1, b5, 1)
	var lieutenant := _character(31, 2, b5, 2)
	assert_eq(economy.spend(ensign, supplier, 100, "fuel"), Economy.Spend.REFUSED_RANK)
	assert_eq(economy.spend(lieutenant, supplier, 100, "fuel"), Economy.Spend.SPENT)
	assert_eq(economy.treasury(b5).balance, 900)
	assert_eq(supplier.balance, 100)
	assert_eq(economy.wallet_of(lieutenant).balance, 0, "faction money never passes through a wallet")
	var outsider := _character(32, 3, ea, 4)
	assert_eq(economy.spend(outsider, supplier, 100, "fuel", b5), Economy.Spend.REFUSED_NOT_MEMBER,
			"a parent faction's captain cannot spend a child's treasury directly")


func test_a_member_spends_at_most_their_allowance_each_period() -> void:
	economy.ledger.mint(economy.treasury(b5), 10_000, "start")
	economy.set_spending_rules(b5, 2, 500, 400)
	var supplier := economy.ledger.account(Account.Owner.STATION, 1, Account.FUND_OPERATING)
	var ivanova := _character(40, 1, b5, 3)
	var garibaldi := _character(41, 2, b5, 3)
	assert_eq(economy.spend(ivanova, supplier, 300, "missiles"), Economy.Spend.SPENT)
	assert_eq(economy.spend(ivanova, supplier, 300, "more missiles"), Economy.Spend.REFUSED_ALLOWANCE)
	assert_eq(economy.spend(ivanova, supplier, 200, "the rest"), Economy.Spend.SPENT)
	assert_eq(economy.spend(garibaldi, supplier, 400, "security"), Economy.Spend.SPENT,
			"each member has their own allowance")
	economy.run_period(factions)
	assert_eq(economy.spend(ivanova, supplier, 300, "next period"), Economy.Spend.SPENT,
			"a new period, a fresh allowance")
	assert_eq(supplier.balance, 1200)


func test_a_spend_over_the_threshold_waits_for_the_leader() -> void:
	economy.ledger.mint(economy.treasury(b5), 10_000, "start")
	economy.set_spending_rules(b5, 2, 500, 400)
	var supplier := economy.ledger.account(Account.Owner.STATION, 1, Account.FUND_OPERATING)
	var sinclair := _character(50, 1, b5, 4)
	b5.leader_id = sinclair.pilot_id
	var ivanova := _character(51, 2, b5, 3)
	assert_eq(economy.spend(ivanova, supplier, 2000, "a new Starfury"), Economy.Spend.NEEDS_APPROVAL)
	assert_eq(supplier.balance, 0, "nothing moves before the leader says so")
	var waiting := economy.pending(b5)
	assert_eq(waiting.size(), 1)
	var request: Dictionary = waiting[0]
	assert_eq([request.amount, request.reason], [2000, "a new Starfury"])
	assert_false(economy.approve(ivanova, request.id), "only the leader approves")
	assert_true(economy.approve(sinclair, request.id))
	assert_eq(supplier.balance, 2000)
	assert_eq(economy.pending(b5), [], "an approved request is done")
	assert_false(economy.approve(sinclair, request.id), "and is paid only once")
	assert_eq(economy.spend(ivanova, supplier, 2000, "another"), Economy.Spend.NEEDS_APPROVAL)
	assert_true(economy.deny(sinclair, economy.pending(b5)[0].id))
	assert_eq(supplier.balance, 2000, "a denied request pays nothing")
	assert_eq(economy.spend(sinclair, supplier, 3000, "the leader's own"), Economy.Spend.SPENT,
			"the leader spends without asking")


func test_the_leader_reads_an_audit_of_every_spend() -> void:
	economy.ledger.mint(economy.treasury(b5), 10_000, "start")
	economy.set_spending_rules(b5, 2, 500, 400)
	var supplier := economy.ledger.account(Account.Owner.STATION, 1, Account.FUND_OPERATING)
	var sinclair := _character(60, 1, b5, 4)
	b5.leader_id = sinclair.pilot_id
	var ivanova := _character(61, 2, b5, 3)
	var ensign := _character(62, 3, b5, 1)
	economy.spend(ivanova, supplier, 300, "missiles")
	economy.spend(ensign, supplier, 50, "coffee")
	economy.spend(ivanova, supplier, 2000, "a Starfury")
	economy.approve(sinclair, economy.pending(b5)[0].id)
	var who := economy.wallet_of(ivanova).id
	var lines := (await _audit(economy, sinclair)).map(
			func(e: Dictionary) -> Array: return [e.wallet_id, e.amount, e.reason, e.outcome])
	assert_eq(lines, [
		[who, 300, "missiles", &"spent"],
		[economy.wallet_of(ensign).id, 50, "coffee", &"refused_rank"],
		[who, 2000, "a Starfury", &"needs_approval"],
		[who, 2000, "a Starfury", &"approved"],
	])
	assert_eq(await _audit(economy, ivanova), [], "only the leader reads it")


func test_parents_send_stipends_down_and_children_send_tax_up() -> void:
	economy.ledger.mint(economy.treasury(ea), 10_000, "start")
	economy.set_stipend(b5, 1000)
	economy.set_tax(b5, 100)
	economy.run_period(factions)
	assert_eq(economy.treasury(b5).balance, 900, "1000 down, 100 back up")
	assert_eq(economy.treasury(ea).balance, 9100)
	economy.run_period(factions)
	assert_eq(economy.treasury(b5).balance, 1800, "every period")


func test_an_npc_faction_is_topped_up_to_its_floor() -> void:
	economy.ledger.mint(economy.treasury(ea), 10_000, "start")
	economy.set_stipend(b5, 0, 2500)
	economy.ledger.mint(economy.treasury(b5), 1000, "its own")
	economy.run_period(factions)
	assert_eq(economy.treasury(b5).balance, 2500, "the parent makes up the difference")
	assert_eq(economy.treasury(ea).balance, 8500, "real money, from the parent's treasury")
	economy.run_period(factions)
	assert_eq(economy.treasury(ea).balance, 8500, "nothing more while at the floor")


func test_a_parent_never_pays_more_than_it_has() -> void:
	economy.ledger.mint(economy.treasury(ea), 300, "start")
	economy.set_stipend(b5, 1000)
	economy.run_period(factions)
	assert_eq(economy.treasury(b5).balance, 300, "what the parent had")
	assert_eq(economy.treasury(ea).balance, 0)


func test_a_stipend_comes_from_the_faction_it_names() -> void:
	var wing := factions.create("Alpha Wing", true, false, b5)
	economy.ledger.mint(economy.treasury(ea), 10_000, "start")
	economy.ledger.mint(economy.treasury(b5), 10_000, "start")
	economy.set_stipend(wing, 1000, 0, ea)
	economy.run_period(factions)
	assert_eq(economy.treasury(wing).balance, 1000)
	assert_eq(economy.treasury(ea).balance, 9000)
	assert_eq(economy.treasury(b5).balance, 10_000, "not its parent")


func test_a_new_stipend_is_paid_at_once_and_then_by_the_period() -> void:
	economy.ledger.mint(economy.treasury(ea), 10_000, "start")
	economy.open_stipend(b5, 1000, ea, factions)
	economy.open_stipend(b5, 1000, ea, factions)
	assert_eq(economy.treasury(b5).balance, 1000, "once")
	economy.open_stipend(b5, 1500, ea, factions)
	assert_eq(economy.treasury(b5).balance, 1000, "a change isn't a first")
	economy.run_period(factions)
	assert_eq(economy.treasury(b5).balance, 2500)
	economy.open_stipend(b5, 0, null, factions)
	economy.run_period(factions)
	assert_eq(economy.treasury(b5).balance, 2500, "none any more")


func test_a_giver_short_of_money_gives_what_it_has_and_owes_nothing() -> void:
	var wing := factions.create("Alpha Wing", true, false, b5)
	economy.ledger.mint(economy.treasury(ea), 1500, "start")
	economy.open_stipend(b5, 1000, ea, factions)
	economy.open_stipend(wing, 1000, ea, factions)
	assert_eq([economy.treasury(b5).balance, economy.treasury(wing).balance, economy.treasury(ea).balance],
			[1000, 500, 0], "in the order they are listed")
	economy.ledger.mint(economy.treasury(ea), 5000, "taxes")
	economy.open_stipend(wing, 1000, ea, factions)
	assert_eq(economy.treasury(wing).balance, 500, "its first was paid, if short")
	economy.run_period(factions)
	assert_eq([economy.treasury(b5).balance, economy.treasury(wing).balance], [2000, 1500], "the shortfall isn't made up")


func test_leaving_keeps_the_wallet_and_pays_military_severance() -> void:
	economy.ledger.mint(economy.treasury(b5), 10_000, "start")
	economy.set_severance(b5, 10)  # 10 credits per rank step per hour online.
	var garibaldi := _character(70, 2, b5, 3)  # Commander: rank 3, the 4th step.
	economy.ledger.mint(economy.wallet_of(garibaldi), 500, "his own")
	economy.add_service(garibaldi, 3600)
	economy.add_service(garibaldi, 3600)  # The tick adds online time as it passes.
	assert_eq(economy.leave_faction(garibaldi), 80, "(3 + 1) steps x 10 x 2 hours")
	assert_eq(economy.wallet_of(garibaldi).balance, 580, "his wallet goes with him")
	assert_eq(economy.treasury(b5).balance, 9920, "paid by the faction; the rest stays")
	assert_false(70 in b5.member_ids)
	assert_eq(garibaldi.faction_id, FactionRegistry.NO_FACTION)


func test_service_counts_only_in_the_faction_served() -> void:
	economy.ledger.mint(economy.treasury(b5), 10_000, "start")
	economy.set_severance(b5, 10)
	var garibaldi := _character(70, 2, b5, 0)
	economy.add_service(garibaldi, 7200)
	assert_eq(economy.leave_faction(garibaldi), 20, "the lowest rank still earns a step")
	b5.add_member(garibaldi)
	assert_eq(economy.leave_faction(garibaldi), 0, "rejoining starts service afresh")
	var trader := _character(71, 3, factions.create("Free traders", true), 4)
	economy.add_service(trader, 36_000)
	assert_eq(economy.leave_faction(trader), 0, "no severance where none is set (civilians)")


func test_a_leader_who_leaves_leads_no_more() -> void:
	var sinclair := _character(72, 4, b5, 4)
	b5.leader_id = sinclair.pilot_id
	economy.leave_faction(sinclair)
	assert_eq(b5.leader_id, 0)


func test_an_economy_survives_the_world_state_save() -> void:
	var state := WorldState.new()
	state.factions = factions
	economy = state.economy
	economy.ledger.mint(economy.treasury(ea), 10_000, "start")
	economy.set_spending_rules(b5, 2, 500, 400)
	economy.set_stipend(b5, 1000, 3000)
	economy.set_tax(b5, 100)
	economy.set_severance(b5, 10)
	economy.run_period(factions)  # b5: 1000 + 2000 floor - 100 tax = 2900.
	var supplier := economy.ledger.account(Account.Owner.STATION, 1, Account.FUND_OPERATING)
	var sinclair := _character(80, 1, b5, 4)
	b5.leader_id = sinclair.pilot_id
	var ivanova := _character(81, 2, b5, 3)
	economy.spend(ivanova, supplier, 350, "spares")
	economy.spend(ivanova, supplier, 1000, "a shuttle")
	economy.add_service(ivanova, 3600)

	var copy := Economy.from_data(bytes_to_var(var_to_bytes(state.economy.to_data())))
	assert_eq(copy.treasury(b5).balance, 2550)
	assert_eq(copy.ledger.get_account(supplier.id).balance, 350)
	assert_eq(copy.ledger.entries(), economy.ledger.entries())
	assert_eq(copy.spend(ivanova, supplier, 200, "more"), Economy.Spend.REFUSED_ALLOWANCE,
			"this period's spending is remembered")
	assert_eq((await _audit(copy, sinclair)).size(), 3, "the audit is kept")
	assert_true(copy.approve(sinclair, copy.pending(b5)[0].id), "a waiting request still waits")
	copy.run_period(factions)
	assert_eq(copy.treasury(b5).balance, 2900, "1550 + 1000 stipend + 450 to the floor - 100 tax")
	assert_eq(copy.leave_faction(ivanova), 40, "service is kept: (3 + 1) x 10 x 1 hour")
	var garibaldi := _character(82, 3, b5, 3)
	copy.spend(garibaldi, supplier, 1000, "a second shuttle")
	assert_gt(copy.pending(b5)[0].id, economy.pending(b5)[0].id, "request IDs are never reused")


func test_a_member_who_leaves_takes_their_requests_with_them() -> void:
	economy.ledger.mint(economy.treasury(b5), 10_000, "start")
	economy.set_spending_rules(b5, 2, 500, 400)
	var supplier := economy.ledger.account(Account.Owner.STATION, 1, Account.FUND_OPERATING)
	var sinclair := _character(90, 1, b5, 4)
	b5.leader_id = sinclair.pilot_id
	var talia := _character(91, 2, b5, 3)
	economy.spend(talia, supplier, 2000, "a favour")
	economy.leave_faction(talia)
	assert_eq(economy.pending(b5), [], "nobody is left to want it")
	assert_eq((await _audit(economy, sinclair))[-1].outcome, &"withdrawn")
	assert_eq(supplier.balance, 0)


func test_only_members_leave_a_trace_in_a_faction_audit() -> void:
	var sinclair := _character(92, 1, b5, 4)
	b5.leader_id = sinclair.pilot_id
	var outsider := _character(93, 3, ea, 4)
	var supplier := economy.ledger.account(Account.Owner.STATION, 1, Account.FUND_OPERATING)
	assert_eq(economy.spend(outsider, supplier, 100, "x", b5), Economy.Spend.REFUSED_NOT_MEMBER)
	assert_eq(await _audit(economy, sinclair), [], "an outsider can't fill another faction's audit")
