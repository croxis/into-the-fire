extends GutTest
## Ledger (economy slice 1): every credit lives in an Account (whole credits,
## int64), and every movement is a logged transfer between two accounts. Built
## without nodes, as WorldState is.

var ledger: Ledger


func before_each() -> void:
	ledger = Ledger.new()


func test_a_transfer_moves_credits_and_is_logged() -> void:
	var ea := ledger.account(Account.Owner.FACTION, 1)
	var b5 := ledger.account(Account.Owner.FACTION, 2)
	ledger.mint(ea, 1000, "scenario start")
	assert_true(ledger.transfer(ea, b5, 300, "budget"))
	assert_eq(ea.balance, 700)
	assert_eq(b5.balance, 300)
	var last: Dictionary = ledger.entries()[-1]
	assert_eq([last.from, last.to, last.amount, last.reason], [ea.id, b5.id, 300, "budget"])


func test_a_transfer_never_overdraws_and_moves_whole_positive_amounts() -> void:
	var a := ledger.account(Account.Owner.PLAYER, 1)
	var b := ledger.account(Account.Owner.PLAYER, 2)
	ledger.mint(a, 100, "start")
	var logged := ledger.entries().size()
	assert_false(ledger.transfer(a, b, 101, "too much"), "more than it holds")
	assert_false(ledger.transfer(a, b, 0, "nothing"))
	assert_false(ledger.transfer(a, b, -50, "a negative pull"))
	assert_false(ledger.transfer(a, a, 10, "to itself"))
	assert_eq([a.balance, b.balance], [100, 0])
	assert_eq(ledger.entries().size(), logged, "a refused transfer leaves no entry")


func test_each_owner_and_fund_has_one_account() -> void:
	var wallet := ledger.account(Account.Owner.PLAYER, 7)
	assert_same(ledger.account(Account.Owner.PLAYER, 7), wallet, "asked again: the same account")
	assert_ne(ledger.account(Account.Owner.CHARACTER, 7), wallet, "an NPC's pilot 7 is someone else")
	var operating := ledger.account(Account.Owner.STATION, 3, Account.FUND_OPERATING)
	var build := ledger.account(Account.Owner.STATION, 3, Account.FUND_BUILD)
	assert_ne(operating, build, "a station keeps two funds")
	assert_same(ledger.get_account(build.id), build)


func test_balances_and_the_log_survive_a_save() -> void:
	var treasury := ledger.account(Account.Owner.FACTION, 1)
	var fund := ledger.account(Account.Owner.STATION, 4, Account.FUND_BUILD)
	ledger.mint(treasury, 9_007_199_254_740_993, "more than a float holds exactly")
	ledger.transfer(treasury, fund, 5, "upkeep")
	# Saves store var_to_bytes blobs (SQLite) or text (the development backend).
	var from_bytes := Ledger.from_data(bytes_to_var(var_to_bytes(ledger.to_data())))
	var from_text := Ledger.from_data(str_to_var(var_to_str(ledger.to_data())))
	for copy: Ledger in [from_bytes, from_text]:
		assert_eq(copy.account(Account.Owner.FACTION, 1).balance, 9_007_199_254_740_988)
		assert_eq(copy.account(Account.Owner.STATION, 4, Account.FUND_BUILD).balance, 5)
		assert_eq(copy.entries(), ledger.entries())
		var fresh := copy.account(Account.Owner.PLAYER, 1)
		assert_gt(fresh.id, fund.id, "a loaded ledger never reuses an account ID")


func test_no_balance_passes_the_int64_limit() -> void:
	var a := ledger.account(Account.Owner.FACTION, 1)
	var b := ledger.account(Account.Owner.FACTION, 2)
	assert_true(ledger.mint(a, 9_223_372_036_854_775_000, "nearly all there can be"))
	assert_false(ledger.mint(a, 1000, "past the limit"), "it would wrap negative")
	ledger.mint(b, 1000, "a little")
	assert_false(ledger.transfer(b, a, 1000, "past the limit"))
	assert_eq([a.balance, b.balance], [9_223_372_036_854_775_000, 1000])
