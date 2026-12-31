extends GutTest
## Saves slice 7 (#42): a world's money in its database: accounts, transfers,
## and each faction's rules, allowances, requests and audit. Saved with the
## world (WorldSave), in-memory databases only.

## 2^53 + 1: the first integer a float can't hold.
const BEYOND_DOUBLE := 9_007_199_254_740_993

var store: SaveStore
var galaxy: Galaxy
var economy: Economy
var b5: Faction
var sinclair: Character
var ivanova: Character
var supplier: Account


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	galaxy = _galaxy()
	economy = galaxy.state.economy
	b5 = galaxy.factions.create("Babylon 5")
	sinclair = _character(50, 1, 4)
	b5.leader_id = sinclair.pilot_id
	ivanova = _character(51, 2, 3)
	supplier = economy.ledger.account(Account.Owner.STATION, 1, Account.FUND_OPERATING)


func after_each() -> void:
	galaxy.saver.store = null  # No shutdown save into a closed store.
	store.close()
	NetworkTime._tick = 0


func _galaxy() -> Galaxy:
	var g: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(g)
	g.active_galaxy = true  # A world, as far as saving goes; nothing built.
	return g


func _character(pilot_id: int, player_id: int, rank: int) -> Character:
	var c: Character = autofree(Character.new())
	c.faction_registry = galaxy.factions
	c.pilot_id = pilot_id
	c._player_pilot_id = player_id
	c.rank = rank
	b5.add_member(c)
	return c


## The save's economy, as a restarted server gets it.
func _reload() -> Economy:
	var after := _galaxy()
	WorldSave.load_from(store).restore(after)
	return after.state.economy


func test_balances_and_transfers_come_back_exact() -> void:
	economy.ledger.clock = func() -> int: return 1_800_000_000
	NetworkTime._tick = 77
	economy.ledger.mint(economy.treasury(b5), BEYOND_DOUBLE, "scenario start")
	economy.ledger.transfer(economy.treasury(b5), supplier, 5, "upkeep")
	assert_eq(WorldSave.save(galaxy, store, 100), OK)
	var after := _reload()
	assert_eq(after.treasury(b5).balance, 9_007_199_254_740_988)
	assert_eq(after.ledger.account(Account.Owner.STATION, 1, Account.FUND_OPERATING).balance, 5)
	assert_eq(store.query("SELECT seq, tick, unix, from_id, to_id, amount, reason FROM transfers ORDER BY seq"), [
		{"seq": 1, "tick": 77, "unix": 1_800_000_000, "from_id": 0, "to_id": economy.treasury(b5).id,
				"amount": BEYOND_DOUBLE, "reason": "scenario start"},
		{"seq": 2, "tick": 77, "unix": 1_800_000_000, "from_id": economy.treasury(b5).id,
				"to_id": supplier.id, "amount": 5, "reason": "upkeep"},
	])
	assert_gt(after.ledger.account(Account.Owner.PLAYER, 9).id, supplier.id, "no account ID is reused")


func test_faction_rules_allowances_and_requests_come_back() -> void:
	economy.ledger.mint(economy.treasury(b5), 10_000, "start")
	var ea := galaxy.factions.create("Earth Alliance")
	b5.parent_faction = ea
	economy.ledger.mint(economy.treasury(ea), 10_000, "start")
	economy.set_spending_rules(b5, 2, 500, 400)
	economy.set_stipend(b5, 1000, 9_800)
	economy.set_tax(b5, 100)
	economy.set_severance(b5, 10)
	economy.add_service(ivanova, 3600)
	economy.spend(ivanova, supplier, 350, "spares")
	economy.spend(ivanova, supplier, 1000, "a shuttle")
	assert_eq(WorldSave.save(galaxy, store, 100), OK)
	var after := _reload()
	assert_eq(after.treasury(b5).balance, 9650)
	assert_eq(after.spend(ivanova, supplier, 200, "more"), Economy.Spend.REFUSED_ALLOWANCE,
			"this period's spending is remembered")
	var waiting := after.pending(b5)
	assert_eq(waiting.map(func(r: Dictionary) -> Array: return [r.amount, r.reason]), [[1000, "a shuttle"]])
	assert_true(after.approve(sinclair, waiting[0].id), "the leader can still approve it")
	assert_eq(after.treasury(b5).balance, 8650)
	assert_eq(after.spend(ivanova, supplier, 2000, "another"), Economy.Spend.NEEDS_APPROVAL)
	assert_gt(after.pending(b5)[0].id, waiting[0].id, "no request ID is reused")
	after.run_period(galaxy.factions)
	assert_eq(after.treasury(b5).balance, 9700, "8650 + 1000 stipend + 150 to the floor - 100 tax")
	assert_eq(after.leave_faction(ivanova), 40, "service: (3 + 1) steps x 10 x 1 hour")


func test_who_gives_a_stipend_is_saved() -> void:
	var ea := galaxy.factions.create("Earth Alliance")
	economy.ledger.mint(economy.treasury(ea), 10_000, "start")
	economy.set_stipend(b5, 1000, 0, ea)
	assert_eq(WorldSave.save(galaxy, store, 100), OK)
	assert_eq(store.query("SELECT faction_id, stipend, stipend_from_id FROM faction_payments"),
			[{"faction_id": b5.faction_id, "stipend": 1000, "stipend_from_id": ea.faction_id}])
	var after := _reload()
	after.run_period(galaxy.factions)
	assert_eq(after.treasury(b5).balance, 1000, "b5 has no parent")


func test_saving_twice_writes_each_transfer_once() -> void:
	economy.ledger.mint(supplier, 10, "one")
	WorldSave.save(galaxy, store, 100)
	economy.ledger.mint(supplier, 20, "two")
	assert_eq(WorldSave.save(galaxy, store, 200), OK)
	assert_eq(store.query("SELECT amount FROM transfers ORDER BY seq"), [{"amount": 10}, {"amount": 20}])
	assert_eq(_reload().ledger.get_account(supplier.id).balance, 30)


## What a history read answers, waiting for the database to.
func _read(reading: Callable) -> Array:
	var got := []
	reading.call(func(rows: Array[Dictionary]) -> void: got.append(rows))
	store.flush()
	await wait_process_frames(2)
	assert_eq(got.size(), 1, "answered once")
	return got[0] if got else []


func _reasons(rows: Array) -> Array:
	return rows.map(func(r: Dictionary) -> String: return r.reason)


func _use_saver() -> void:
	galaxy.saver.store = store
	galaxy.saver.interval_seconds = 600.0


func test_saved_history_leaves_memory_and_is_read_from_the_database() -> void:
	_use_saver()
	var treasury := economy.treasury(b5)
	economy.ledger.mint(treasury, 1000, "start")
	economy.spend(sinclair, supplier, 100, "missiles")
	galaxy.saver.advance(601.0)
	economy.spend(sinclair, supplier, 200, "fuel")
	assert_eq(economy.ledger.entries().size(), 3, "kept until the save is known to be written")
	galaxy.saver.advance(601.0)  # Learns that the first one was.
	assert_eq(_reasons(economy.ledger.entries()), ["fuel"])
	economy.ledger.mint(supplier, 5, "not the treasury's")
	economy.ledger.mint(treasury, 7, "after the save")
	assert_eq(_reasons(await _read(func(done: Callable) -> void: economy.statement(sinclair, b5, done))),
			["start", "missiles", "fuel", "after the save"], "database and memory, each row once, oldest first")
	var audit := await _read(func(done: Callable) -> void: economy.audit(sinclair, b5, done))
	assert_eq(_reasons(audit), ["missiles", "fuel"])
	assert_eq([audit[0].wallet_id, audit[0].to, audit[0].amount, audit[0].outcome],
			[economy.wallet_of(sinclair).id, supplier.id, 100, &"spent"])


func test_a_shutdown_and_restart_keep_the_history_readable() -> void:
	_use_saver()
	economy.ledger.mint(economy.treasury(b5), 1000, "start")
	economy.spend(sinclair, supplier, 100, "missiles")
	assert_eq(galaxy.saver.save_now(), OK)
	assert_eq(economy.ledger.entries(), [], "a save waited for is known to be written")
	var after := _reload()
	assert_eq(after.ledger.entries(), [], "history stays in the database")
	after.spend(sinclair, supplier, 50, "after the restart")
	assert_eq(_reasons(await _read(func(done: Callable) -> void: after.statement(sinclair, b5, done))),
			["start", "missiles", "after the restart"])
	assert_eq(_reasons(await _read(func(done: Callable) -> void: after.audit(sinclair, b5, done))),
			["missiles", "after the restart"])


func test_a_failed_autosave_loses_no_history() -> void:
	_use_saver()
	economy.ledger.mint(economy.treasury(b5), 1000, "start")
	store.queue_transaction([["INSERT INTO no_such_table VALUES (1)"]])
	galaxy.saver.advance(601.0)
	galaxy.saver.advance(601.0)
	economy.ledger.mint(economy.treasury(b5), 5, "later")
	assert_eq(galaxy.saver.save_now(), OK)
	assert_engine_error("SQL error")
	assert_eq(store.query("SELECT reason FROM transfers ORDER BY seq"), [{"reason": "start"}, {"reason": "later"}])


func test_history_is_read_a_page_at_a_time_newest_page_first() -> void:
	_use_saver()
	for i in 5:
		economy.ledger.mint(economy.treasury(b5), 1, "t%d" % (i + 1))
	galaxy.saver.save_now()
	for i in 2:
		economy.ledger.mint(economy.treasury(b5), 1, "t%d" % (i + 6))
	var page := await _read(func(done: Callable) -> void: economy.statement(sinclair, b5, done, 0, 3))
	assert_eq(_reasons(page), ["t5", "t6", "t7"])
	page = await _read(func(done: Callable) -> void: economy.statement(sinclair, b5, done, page[0].seq, 3))
	assert_eq(_reasons(page), ["t2", "t3", "t4"])
	page = await _read(func(done: Callable) -> void: economy.statement(sinclair, b5, done, page[0].seq, 3))
	assert_eq(_reasons(page), ["t1"])


func test_only_the_leader_reads_either_list() -> void:
	_use_saver()
	economy.ledger.mint(economy.treasury(b5), 1000, "start")
	economy.spend(sinclair, supplier, 100, "missiles")
	galaxy.saver.save_now()
	assert_eq(await _read(func(done: Callable) -> void: economy.audit(ivanova, b5, done)), [])
	assert_eq(await _read(func(done: Callable) -> void: economy.statement(ivanova, b5, done)), [])


func test_a_new_world_drops_the_old_ones_history() -> void:
	_use_saver()
	economy.ledger.mint(supplier, 1000, "old world")
	galaxy.saver.save_now()
	galaxy.state.economy = Economy.new()  # As a restart does.
	galaxy.state.economy.ledger.mint(galaxy.state.economy.treasury(b5), 5, "new world")
	assert_eq(galaxy.saver.save_now(), OK)
	assert_eq(store.query("SELECT reason FROM transfers"), [{"reason": "new world"}])


const DAY := 86_400


## The archived history of [param account]: [balance, total_in, total_out, transfers].
func _checkpoint(account: Account) -> Array:
	var rows := store.query("SELECT balance, total_in, total_out, transfers FROM transfer_checkpoints"
			+ " WHERE account_id = ?", [account.id])
	return rows[0].values() if rows.size() == 1 else []


## Each account's balance, from its checkpoint and the transfers left.
func _balance_by_history(account: Account) -> int:
	var archived := _checkpoint(account)
	var total: int = archived[0] if archived else 0
	for t in store.query("SELECT from_id, to_id, amount FROM transfers"):
		total += t.amount if t.to_id == account.id else 0
		total -= t.amount if t.from_id == account.id else 0
	return total


func test_old_transfers_are_archived_into_checkpoints_and_balances_stay() -> void:
	_use_saver()
	galaxy.saver.ledger_days = 30
	var now := int(Time.get_unix_time_from_system())
	var treasury := economy.treasury(b5)
	economy.ledger.clock = func() -> int: return now - 60 * DAY
	economy.ledger.mint(treasury, BEYOND_DOUBLE, "long ago")
	economy.spend(sinclair, supplier, 100, "old missiles")
	economy.ledger.clock = func() -> int: return now - 31 * DAY
	economy.ledger.transfer(supplier, treasury, 30, "a refund")
	economy.ledger.clock = func() -> int: return now - 29 * DAY
	economy.spend(sinclair, supplier, 50, "last month's fuel")
	assert_eq(galaxy.saver.save_now(), OK)
	assert_eq(store.query("SELECT reason FROM transfers"), [{"reason": "last month's fuel"}])
	assert_eq(store.query("SELECT reason FROM faction_audit"), [{"reason": "last month's fuel"}],
			"the audit is trimmed by the same age")
	assert_eq(_checkpoint(treasury), [9_007_199_254_740_923, 9_007_199_254_741_023, 100, 3])
	assert_eq(_checkpoint(supplier), [70, 100, 30, 2])
	for account: Account in [treasury, supplier]:
		assert_eq(_balance_by_history(account), account.balance, "checkpoint + what is left = balance")
		assert_eq(_reload().ledger.get_account(account.id).balance, account.balance, "balances never change")


func test_archiving_again_adds_to_the_checkpoint() -> void:
	_use_saver()
	galaxy.saver.ledger_days = 30
	var now := int(Time.get_unix_time_from_system())
	economy.ledger.clock = func() -> int: return now - 60 * DAY
	economy.ledger.mint(supplier, 100, "one")
	galaxy.saver.save_now()
	economy.ledger.mint(supplier, 20, "two")
	galaxy.saver.save_now()
	galaxy.saver.save_now()  # Nothing old left: nothing counted twice.
	assert_eq(_checkpoint(supplier), [120, 120, 0, 2])
	assert_eq(store.query("SELECT seq FROM transfers"), [])
	var after := _reload()
	after.ledger.mint(after.ledger.get_account(supplier.id), 1, "three")
	assert_eq(after.ledger.entries()[0].seq, 3, "an archived transfer's number is not used again")


func test_autosaves_archive_too_and_never_a_row_still_in_memory() -> void:
	_use_saver()
	galaxy.saver.ledger_days = 30
	var now := int(Time.get_unix_time_from_system())
	economy.ledger.clock = func() -> int: return now - 60 * DAY
	economy.ledger.mint(supplier, 100, "one")
	galaxy.saver.advance(601.0)
	assert_eq(store.flush(), OK)
	assert_eq(_checkpoint(supplier), [], "its save is not yet known to be written: it would be written again")
	galaxy.saver.advance(601.0)
	assert_eq(store.flush(), OK)
	assert_eq(_checkpoint(supplier), [100, 100, 0, 1])
	assert_eq(_balance_by_history(supplier), 100)


func test_history_is_kept_by_default() -> void:
	_use_saver()
	economy.ledger.clock = func() -> int: return 1
	economy.ledger.mint(supplier, 100, "1970")
	galaxy.saver.save_now()
	galaxy.saver.save_now()
	assert_eq(store.query("SELECT reason FROM transfers"), [{"reason": "1970"}])


func test_a_new_world_drops_the_old_ones_checkpoints() -> void:
	_use_saver()
	galaxy.saver.ledger_days = 1
	economy.ledger.clock = func() -> int: return 1
	economy.ledger.mint(supplier, 100, "old world")
	galaxy.saver.save_now()
	assert_eq(_checkpoint(supplier), [100, 100, 0, 1])
	galaxy.state.economy = Economy.new()
	galaxy.saver.save_now()
	assert_eq(store.query("SELECT * FROM transfer_checkpoints"), [])


func test_a_format_4_save_gets_an_empty_economy_and_keeps_money_from_then_on() -> void:
	assert_eq(WorldSave.save(galaxy, store, 100), OK)
	var undo := []
	for table in store.tables():
		if table in EconomySave.REWRITTEN + ["transfers", "transfer_checkpoints", "faction_audit"]:
			undo.append(["DROP TABLE " + table])
	assert_eq(undo.size(), 11)
	for column in ["qx", "qy", "qz", "qw"]:  # Format 7's.
		undo.append(["ALTER TABLE object_rails DROP COLUMN " + column])
	assert_eq(store.transaction(undo + [store.version_statement(4)]), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)
	var after := _reload()
	assert_eq(after.treasury(b5).balance, 0)
	after.ledger.mint(after.treasury(b5), 5, "first pay")
	assert_eq(after.ledger.entries()[0].seq, 1)


func test_a_continued_world_has_its_money() -> void:
	var first: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child(first)
	assert_true(first.start_new_world())
	first.saver.store = store
	var earthforce := first.factions.find_by_name("Earth Alliance")
	first.state.economy.ledger.mint(first.state.economy.treasury(earthforce), BEYOND_DOUBLE, "start")
	var before := first.state.economy.treasury(earthforce).balance
	assert_gte(before, BEYOND_DOUBLE)
	first.saver.save_now()
	first.saver.store = null
	remove_child(first)
	first.free()
	var second: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(second)
	assert_true(second.continue_world(WorldSave.load_from(store)))
	earthforce = second.factions.find_by_name("Earth Alliance")
	assert_eq(second.state.economy.treasury(earthforce).balance, before, "nor any starting money again")


func test_an_archive_that_fails_does_not_make_the_autosave_a_failed_one() -> void:
	_use_saver()
	galaxy.saver.ledger_days = 30
	economy.ledger.clock = func() -> int: return 1
	economy.ledger.mint(supplier, 100, "old")
	galaxy.saver.save_now()
	assert_eq(_checkpoint(supplier), [100, 100, 0, 1])
	store.execute("CREATE TRIGGER full BEFORE INSERT ON transfer_checkpoints BEGIN SELECT RAISE(ABORT, 'full'); END")
	economy.ledger.mint(supplier, 20, "older than 30 days too")
	galaxy.saver.save_now()  # Written; its archive fails.
	economy.ledger.mint(supplier, 3, "next")
	galaxy.saver.advance(601.0)  # Written; its archive fails.
	galaxy.saver.advance(601.0)
	assert_eq(economy.ledger.entries(), [], "the saves were good: nothing stays in memory")
	assert_eq(_balance_by_history(supplier), 123, "and what was not archived is still there")
	store.flush()
	await wait_process_frames(2)
	for i in 3:
		assert_engine_error("SQL error")


func test_history_asked_of_a_closed_store_is_answered_empty() -> void:
	_use_saver()
	economy.ledger.mint(economy.treasury(b5), 1000, "start")
	galaxy.saver.save_now()
	galaxy.saver.store = null
	store.close()
	var got := []
	economy.statement(sinclair, b5, func(rows: Array[Dictionary]) -> void: got.append(rows))
	await wait_process_frames(2)
	assert_push_error("before open()")
	assert_eq(got, [[]])


func test_whoever_asked_may_be_gone_when_the_history_comes() -> void:
	_use_saver()
	economy.ledger.mint(economy.treasury(b5), 1000, "start")
	galaxy.saver.save_now()
	var screen := Node.new()
	economy.statement(sinclair, b5, screen.set_meta.bind(&"rows"))
	screen.free()
	store.flush()
	await wait_process_frames(2)
	assert_eq(store.query("SELECT reason FROM transfers"), [{"reason": "start"}], "no error, no harm")
