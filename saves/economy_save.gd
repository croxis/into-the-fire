class_name EconomySave
extends RefCounted
## A world's money (Economy) in its database (saves slice 7, #42), one table
## per kind of record. Written with the world, in the save's one transaction
## (WorldSave), so balances, their history and the cargo and ships that money
## bought always agree: a crash takes them all back to the last save together
## (owner, 2026-12-21: transfers are never journalled apart).
##
## Accounts and each faction's rules, requests and service are rewritten by
## every save, like the world's other records. History (transfers and
## faction_audit) only grows: a save adds the rows the game holds that the
## last one didn't have, and WorldSaver then lets the game forget them
## (Economy.forget_saved). Read it back with Economy.audit and .statement.
##
## Portable SQL (SaveStore). Account 0 is the world's money source (a mint).

## What factions take and give in trade, and what each member has tied up in cargo and is
## still owed or owes, in hundredths of a credit (format 19, #97; Economy.set_trade_terms).
const TRADE_TABLES := [
	"CREATE TABLE IF NOT EXISTS faction_trade_terms (faction_id BIGINT PRIMARY KEY, share BIGINT, cut BIGINT,"
			+ " cargo_limit BIGINT)",
	"CREATE TABLE IF NOT EXISTS faction_trade_members (faction_id BIGINT, wallet_id BIGINT, tied BIGINT,"
			+ " share_owed BIGINT, cut_owed BIGINT, PRIMARY KEY (faction_id, wallet_id))",
]

const SCHEMA := [
	"CREATE TABLE IF NOT EXISTS accounts (id BIGINT PRIMARY KEY, owner_kind BIGINT, owner_id BIGINT,"
			+ " fund TEXT, balance BIGINT)",
	# tick: game time; unix: real time, which retention counts in.
	"CREATE TABLE IF NOT EXISTS transfers (seq BIGINT PRIMARY KEY, tick BIGINT, unix BIGINT,"
			+ " from_id BIGINT, to_id BIGINT, amount BIGINT, reason TEXT)",
	"CREATE INDEX IF NOT EXISTS transfers_by_from ON transfers (from_id, seq)",
	"CREATE INDEX IF NOT EXISTS transfers_by_to ON transfers (to_id, seq)",
	"CREATE INDEX IF NOT EXISTS transfers_by_unix ON transfers (unix)",
	# What archived transfers came to, one row per account (archive): balance is
	# total_in - total_out; it and the transfers left add up to the account's.
	"CREATE TABLE IF NOT EXISTS transfer_checkpoints (account_id BIGINT PRIMARY KEY, through_unix BIGINT,"
			+ " balance BIGINT, total_in BIGINT, total_out BIGINT, transfers BIGINT)",
	"CREATE TABLE IF NOT EXISTS faction_spending_rules (faction_id BIGINT PRIMARY KEY, min_rank BIGINT,"
			+ " allowance BIGINT, approval_over BIGINT)",
	"CREATE TABLE IF NOT EXISTS faction_allowances_spent (faction_id BIGINT, wallet_id BIGINT, spent BIGINT,"
			+ " PRIMARY KEY (faction_id, wallet_id))",
	"CREATE TABLE IF NOT EXISTS faction_spend_requests (id BIGINT PRIMARY KEY, faction_id BIGINT,"
			+ " wallet_id BIGINT, to_id BIGINT, amount BIGINT, reason TEXT)",
	# stipend_from_id: the faction that gives the stipend; 0: its parent.
	"CREATE TABLE IF NOT EXISTS faction_payments (faction_id BIGINT PRIMARY KEY, stipend BIGINT,"
			+ " stipend_floor BIGINT, tax BIGINT, severance BIGINT, stipend_from_id BIGINT DEFAULT 0)",
	"CREATE TABLE IF NOT EXISTS faction_service (faction_id BIGINT, wallet_id BIGINT, seconds BIGINT,"
			+ " PRIMARY KEY (faction_id, wallet_id))",
	"CREATE TABLE IF NOT EXISTS faction_audit (seq BIGINT PRIMARY KEY, tick BIGINT, unix BIGINT,"
			+ " faction_id BIGINT, wallet_id BIGINT, to_id BIGINT, amount BIGINT, reason TEXT, outcome TEXT)",
	"CREATE INDEX IF NOT EXISTS faction_audit_by_faction ON faction_audit (faction_id, seq)",
	"CREATE INDEX IF NOT EXISTS faction_audit_by_unix ON faction_audit (unix)",
] + TRADE_TABLES

## The tables a save rewrites, emptied first. Never the history.
const REWRITTEN := ["accounts", "faction_spending_rules", "faction_allowances_spent",
		"faction_spend_requests", "faction_payments", "faction_service", "faction_trade_terms",
		"faction_trade_members"]


## [param economy]'s rows, for a save's transaction. Its counters are apart
## (Economy.counters): the save keeps them with the world's others.
static func statements(economy: Economy) -> Array:
	var out := []
	for sql: String in SCHEMA:
		out.append([sql])
	for table: String in REWRITTEN:
		out.append(["DELETE FROM " + table])
	var data := economy.to_data()
	for a: Dictionary in data.ledger.accounts:
		out.append(["INSERT INTO accounts (id, owner_kind, owner_id, fund, balance) VALUES (?, ?, ?, ?, ?)",
				[a.id, a.owner_kind, a.owner_id, String(a.fund), a.balance]])
	# What the game still holds is written whole each time: the last save may
	# have failed, or never been confirmed. A new world holds all of its
	# history (saved_through 0), so an old world's here goes.
	out.append(["DELETE FROM transfers WHERE seq > ?", [data.ledger.saved_through]])
	if data.ledger.saved_through == 0:
		out.append(["DELETE FROM transfer_checkpoints"])
	for t: Dictionary in data.ledger.entries:
		out.append(["INSERT INTO transfers (seq, tick, unix, from_id, to_id, amount, reason)"
				+ " VALUES (?, ?, ?, ?, ?, ?, ?)", [t.seq, t.tick, t.unix, t.from, t.to, t.amount, t.reason]])
	out.append(["DELETE FROM faction_audit WHERE seq > ?", [data.audit_saved_through]])
	for e: Dictionary in data.audits:
		out.append(["INSERT INTO faction_audit (seq, tick, unix, faction_id, wallet_id, to_id, amount, reason,"
				+ " outcome) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", [e.seq, e.tick, e.unix, e.faction_id,
				e.wallet_id, e.to, e.amount, e.reason, String(e.outcome)]])
	for id: int in data.rules:
		var r: Dictionary = data.rules[id]
		out.append(["INSERT INTO faction_spending_rules (faction_id, min_rank, allowance, approval_over)"
				+ " VALUES (?, ?, ?, ?)", [id, r.min_rank, r.allowance, r.approval_over]])
	for key: String in data.spent:
		out.append(["INSERT INTO faction_allowances_spent (faction_id, wallet_id, spent) VALUES (?, ?, ?)",
				_ids(key) + [data.spent[key]]])
	for key: String in data.service:
		out.append(["INSERT INTO faction_service (faction_id, wallet_id, seconds) VALUES (?, ?, ?)",
				_ids(key) + [data.service[key]]])
	for id: int in data.trade_terms:
		var t: Dictionary = data.trade_terms[id]
		out.append(["INSERT INTO faction_trade_terms (faction_id, share, cut, cargo_limit) VALUES (?, ?, ?, ?)",
				[id, t.share, t.cut, t.cargo_limit]])
	var trading := {}
	for of_members: Dictionary in [data.tied, data.share_owed, data.cut_owed]:
		trading.merge(of_members)
	for key: String in trading:
		out.append(["INSERT INTO faction_trade_members (faction_id, wallet_id, tied, share_owed, cut_owed)"
				+ " VALUES (?, ?, ?, ?, ?)", _ids(key) + [data.tied.get(key, 0), data.share_owed.get(key, 0),
				data.cut_owed.get(key, 0)]])
	for r: Dictionary in data.requests.values():
		out.append(["INSERT INTO faction_spend_requests (id, faction_id, wallet_id, to_id, amount, reason)"
				+ " VALUES (?, ?, ?, ?, ?, ?)", [r.id, r.faction_id, r.wallet_id, r.to, r.amount, r.reason]])
	var paying := {}
	for from: Dictionary in [data.stipends, data.taxes, data.severance]:
		paying.merge(from)
	for id: int in paying:
		var stipend: Dictionary = data.stipends.get(id, {"amount": 0, "floor": 0, "from": 0})
		out.append(["INSERT INTO faction_payments (faction_id, stipend, stipend_floor, tax, severance,"
				+ " stipend_from_id) VALUES (?, ?, ?, ?, ?, ?)", [id, stipend.amount, stipend.floor,
				data.taxes.get(id, 0), data.severance.get(id, 0), stipend.from]])
	return out


## Statements that archive [param economy]'s saved history from before
## [param before_unix] (real time), for a transaction of their own: each
## account's transfers become one running summary (transfer_checkpoints), and
## old audit rows go. Balances have their own table, so no money changes. Only
## rows the game no longer holds: one it does would be written again by the
## next save, and counted twice.
static func archive(economy: Economy, before_unix: int) -> Array:
	var saved := economy.saved_marks()
	var old := [saved.transfer, before_unix]
	return [
		["INSERT INTO transfer_checkpoints (account_id, through_unix, balance, total_in, total_out, transfers)"
				+ " SELECT account_id, MAX(unix), SUM(got) - SUM(paid), SUM(got), SUM(paid), COUNT(*) FROM ("
				+ "SELECT to_id AS account_id, unix, amount AS got, 0 AS paid FROM transfers"
				+ " WHERE seq <= ? AND unix < ? AND to_id <> 0"
				+ " UNION ALL SELECT from_id, unix, 0, amount FROM transfers"
				+ " WHERE seq <= ? AND unix < ? AND from_id <> 0) AS moved GROUP BY account_id"
				+ " ON CONFLICT (account_id) DO UPDATE SET through_unix = excluded.through_unix,"
				+ " balance = transfer_checkpoints.balance + excluded.balance,"
				+ " total_in = transfer_checkpoints.total_in + excluded.total_in,"
				+ " total_out = transfer_checkpoints.total_out + excluded.total_out,"
				+ " transfers = transfer_checkpoints.transfers + excluded.transfers", old + old],
		["DELETE FROM transfers WHERE seq <= ? AND unix < ?", old],
		["DELETE FROM faction_audit WHERE seq <= ? AND unix < ?", [saved.audit, before_unix]],
	]


## The economy saved in [param store], with [param next] the save's counters
## (Economy.counters).
## Its history stays there. An empty one for a save from before it (format 4
## and older).
static func load_from(store: SaveStore, next: Dictionary) -> Economy:
	if not store.has_table("accounts"):
		return Economy.new()
	var next_seq: int = next.get("transfer", 1)
	var next_audit: int = next.get("faction_audit", 1)
	var rules := {}
	for r in store.query("SELECT * FROM faction_spending_rules"):
		rules[int(r.faction_id)] = {"min_rank": int(r.min_rank), "allowance": int(r.allowance),
				"approval_over": int(r.approval_over)}
	var spent := {}
	for r in store.query("SELECT * FROM faction_allowances_spent"):
		spent["%d:%d" % [r.faction_id, r.wallet_id]] = int(r.spent)
	var service := {}
	for r in store.query("SELECT * FROM faction_service"):
		service["%d:%d" % [r.faction_id, r.wallet_id]] = int(r.seconds)
	var requests := {}
	for r in store.query("SELECT * FROM faction_spend_requests ORDER BY id"):
		requests[int(r.id)] = {"id": int(r.id), "faction_id": int(r.faction_id), "wallet_id": int(r.wallet_id),
				"to": int(r.to_id), "amount": int(r.amount), "reason": String(r.reason)}
	var stipends := {}
	var taxes := {}
	var severance := {}
	for r in store.query("SELECT * FROM faction_payments"):
		if int(r.stipend) or int(r.stipend_floor):
			stipends[int(r.faction_id)] = {"amount": int(r.stipend), "floor": int(r.stipend_floor),
					"from": int(r.stipend_from_id)}
		if int(r.tax):
			taxes[int(r.faction_id)] = int(r.tax)
		if int(r.severance):
			severance[int(r.faction_id)] = int(r.severance)
	var terms := {}
	var tied := {}
	var share_owed := {}
	var cut_owed := {}
	if store.has_table("faction_trade_terms"):
		for r in store.query("SELECT * FROM faction_trade_terms"):
			terms[int(r.faction_id)] = {"share": int(r.share), "cut": int(r.cut), "cargo_limit": int(r.cargo_limit)}
		for r in store.query("SELECT * FROM faction_trade_members"):
			var key := "%d:%d" % [r.faction_id, r.wallet_id]
			for pair: Array in [[tied, r.tied], [share_owed, r.share_owed], [cut_owed, r.cut_owed]]:
				if int(pair[1]):
					pair[0][key] = int(pair[1])
	var economy := Economy.from_data({
		"ledger": {"next_id": next.get("account", 1), "next_seq": next_seq, "saved_through": next_seq - 1,
				"accounts": store.query("SELECT * FROM accounts ORDER BY id")},
		"rules": rules, "spent": spent, "requests": requests, "next_request": next.get("spend_request", 1),
		"next_audit": next_audit, "audit_saved_through": next_audit - 1,
		"stipends": stipends, "taxes": taxes, "severance": severance, "service": service,
		"trade_terms": terms, "tied": tied, "share_owed": share_owed, "cut_owed": cut_owed,
	})
	economy.history = store
	return economy


## The faction and wallet IDs in one of Economy's "faction ID:wallet ID" keys.
static func _ids(key: String) -> Array:
	return Array(key.split(":")).map(func(id: String) -> int: return int(id))
