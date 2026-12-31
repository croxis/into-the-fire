class_name Economy
extends RefCounted
## A world's money (economy slice 1): its Ledger of accounts, and the rules for
## faction money on top of it. Server only; part of WorldState
## (WorldState.economy), so saves keep it. Needs no nodes: people are passed in
## as Characters, factions as Faction records.

## What a faction member's spend came to.
enum Spend {
	SPENT,
	## Over the faction's approval threshold: waits for its leader (approve).
	NEEDS_APPROVAL,
	REFUSED_NOT_MEMBER,
	REFUSED_RANK,
	## Over what this member may still spend this period.
	REFUSED_ALLOWANCE,
	REFUSED_FUNDS,
}

## What a faction takes and gives in trade until its terms say otherwise (set_trade_terms).
const PROFIT_SHARE := 10
const SELLER_CUT := 25

## Rows a page of history has (audit, statement) unless asked for fewer or more.
const PAGE := 50
const PAGE_MAX := 200

var ledger := Ledger.new()
## faction ID -> {"min_rank", "allowance", "approval_over"}. A faction with
## none: only its leader spends.
var _rules := {}
## "faction ID:wallet ID" -> credits that member spent from that treasury this
## period. Keyed by wallet so a respawn (a new pilot ID) doesn't reset it.
var _spent := {}
## Request ID -> {"id", "faction_id", "wallet_id" (who asked), "to" (account
## ID), "amount", "reason"}: spends waiting for a leader, oldest first.
var _requests := {}
var _next_request := 1
## Every faction's audit that the world's save doesn't have yet (as with
## Ledger's entries): every spend tried, approved or denied, oldest first:
## {"seq", "tick", "unix", "faction_id", "wallet_id" (who spent or asked), "to",
## "amount", "reason", "outcome"}. The outcome is a Spend name in lower case
## (&"spent", &"refused_rank", ...), &"approved", &"denied" or &"withdrawn" (the
## asker left). Only its leader reads it (audit).
var _audits: Array[Dictionary] = []
var _next_audit := 1
var _audit_saved_through := 0
## The world's database, once it holds history this has forgotten; null: all of
## it is here.
var history: SaveStore
## Child faction ID -> {"amount", "floor"}: what its parent sends down each
## period (run_period).
var _stipends := {}
## Child faction ID -> credits it sends up to its parent each period.
var _taxes := {}
## Faction ID -> severance credits per rank step per hour of online service.
## None: no severance (a civilian faction).
var _severance := {}
## "faction ID:wallet ID" -> seconds that member has served online.
var _service := {}
## Faction ID -> {"share", "cut", "cargo_limit"} (set_trade_terms).
var _trade_terms := {}
## "faction ID:wallet ID" (tied_key) -> credits of that treasury the member has tied up in
## cargo: what they bought and nobody has sold yet. Lost cargo counts until the period ends
## (run_period).
var _tied := {}
## "faction ID:wallet ID" -> hundredths of a credit still owed to the faction as its share,
## and to the member as their cut: carried to the next sale, so small sales dodge nothing.
var _share_owed := {}
var _cut_owed := {}


## [param c]'s personal wallet: a player's follows their player ID (every
## character they ever play), an NPC's its pilot ID.
func wallet_of(c: Character) -> Account:
	if c.is_player():
		return ledger.account(Account.Owner.PLAYER, c.get_player_id())
	return ledger.account(Account.Owner.CHARACTER, c.pilot_id)


## [param faction]'s own treasury (a child faction's is its own too).
func treasury(faction: Faction) -> Account:
	return ledger.account(Account.Owner.FACTION, faction.faction_id)


## [param founder] starts a faction of their own (a solo player is a
## one-member faction): top level, open to players, with them as its leader
## and only member, and an empty treasury. Their wallet stays theirs.
func found_faction(factions: FactionRegistry, founder: Character, faction_name: String) -> Faction:
	var f := factions.create(faction_name, true)
	f.add_member(founder)
	if founder.is_player():
		f.leader_player_id = founder.get_player_id()
	else:
		f.leader_id = founder.pilot_id
	treasury(f)
	return f


## Who may spend [param faction]'s treasury and how much: members of
## [param min_rank] and up, each at most [param allowance] credits a period
## (Economy.run_period), any one spend over [param approval_over] waiting for
## the leader. The leader spends without these limits.
func set_spending_rules(faction: Faction, min_rank: int, allowance: int, approval_over: int) -> void:
	_rules[faction.faction_id] = {"min_rank": min_rank, "allowance": allowance,
			"approval_over": approval_over}


## [param spender] pays [param amount] from [param faction]'s treasury
## (default: their own faction's) to [param to]: a purchase for the faction,
## which owns what it buys. Only members spend a treasury, so no one spends a
## parent's (or a child's) directly; money moves between them by stipend (from
## the parent, or the faction it names) and tax (run_period).
## Every try by a member goes in the faction's audit.
func spend(spender: Character, to: Account, amount: int, reason: String,
		faction: Faction = null) -> Spend:
	if faction == null:
		faction = spender.faction
	if faction == null or spender.faction_id != faction.faction_id:
		return Spend.REFUSED_NOT_MEMBER  # Not in its audit: outsiders leave no trace there.
	var result := _try_spend(spender, faction, to, amount, reason)
	_audit(faction.faction_id, wallet_of(spender).id, to.id, amount, reason,
			StringName(Spend.keys()[result].to_lower()))
	return result


func _try_spend(spender: Character, faction: Faction, to: Account, amount: int,
		reason: String) -> Spend:
	var result := may_spend(spender, amount, faction)
	if result == Spend.NEEDS_APPROVAL:
		_requests[_next_request] = {"id": _next_request, "faction_id": faction.faction_id,
				"wallet_id": wallet_of(spender).id, "to": to.id, "amount": amount,
				"reason": reason}
		_next_request += 1
	if result != Spend.SPENT:
		return result
	if not ledger.transfer(treasury(faction), to, amount, reason):
		return Spend.REFUSED_FUNDS
	if not _is_leader(spender, faction):
		var key := _spent_key(spender, faction)
		_spent[key] = _spent.get(key, 0) + amount
	return Spend.SPENT


## What spend would come to for [param amount] credits, without paying, asking
## or leaving a trace: SPENT when it would go through.
func may_spend(spender: Character, amount: int, faction: Faction = null) -> Spend:
	if faction == null:
		faction = spender.faction
	if faction == null or spender.faction_id != faction.faction_id:
		return Spend.REFUSED_NOT_MEMBER
	if not _is_leader(spender, faction):
		var rules: Dictionary = _rules.get(faction.faction_id, {})
		if rules.is_empty() or spender.rank < rules.min_rank:
			return Spend.REFUSED_RANK
		if amount > rules.approval_over:
			return Spend.NEEDS_APPROVAL
		if _spent.get(_spent_key(spender, faction), 0) + amount > rules.allowance:
			return Spend.REFUSED_ALLOWANCE
	return Spend.SPENT if treasury(faction).balance >= amount else Spend.REFUSED_FUNDS


## The most [param spender] can spend of their faction's treasury at once, now,
## without asking its leader; -1 when they may not spend it at all.
func budget_left(spender: Character) -> int:
	if may_spend(spender, 0) in [Spend.REFUSED_NOT_MEMBER, Spend.REFUSED_RANK]:
		return -1
	var held := treasury(spender.faction).balance
	if _is_leader(spender, spender.faction):
		return held
	var rules: Dictionary = _rules[spender.faction_id]
	var left: int = rules.allowance - _spent.get(_spent_key(spender, spender.faction), 0)
	return maxi(mini(held, mini(left, rules.approval_over)), 0)


func _spent_key(spender: Character, faction: Faction) -> String:
	return "%d:%d" % [faction.faction_id, wallet_of(spender).id]


# Trading for oneself and for the faction (#97; owner, 2026-12-27) ---------------

## [param faction]'s terms, in percent of the profit: [param share] it takes from its players'
## trades with their own money, [param cut] it gives whoever sells its cargo; and the credits of
## its money each member may have tied up in cargo ([param cargo_limit]; 0: only its leader buys
## cargo with it). The scenario sets them once; its leader changes
## the share and the limit (FactionLeaders.set_terms, #102).
func set_trade_terms(faction: Faction, share: int, cut: int, cargo_limit: int) -> void:
	_trade_terms[faction.faction_id] = {"share": clampi(share, 0, 100), "cut": clampi(cut, 0, 100),
			"cargo_limit": maxi(cargo_limit, 0)}


## Whether [param faction]'s terms were ever set.
func has_trade_terms(faction: Faction) -> bool:
	return _trade_terms.has(faction.faction_id)


## [param faction]'s terms: {"share", "cut", "cargo_limit"} (set_trade_terms). A copy.
func trade_terms(faction: Faction) -> Dictionary:
	return (_trade_terms.get(faction.faction_id, {"share": PROFIT_SHARE, "cut": SELLER_CUT, "cargo_limit": 0})
			as Dictionary).duplicate()


## What buy_cargo would come to for [param amount] credits. Cargo has its own limit, in place
## of the allowance and approval other purchases need (owner, 2026-12-28); the rank that may
## spend holds for both, where there are spending rules.
func may_buy_cargo(buyer: Character, amount: int) -> Spend:
	var faction := buyer.faction
	if faction == null:
		return Spend.REFUSED_NOT_MEMBER
	if not _is_leader(buyer, faction):
		var limit: int = trade_terms(faction).cargo_limit
		if limit == 0 or buyer.rank < int(_rules.get(faction.faction_id, {}).get("min_rank", 0)):
			return Spend.REFUSED_RANK
		if tied_up_by(buyer) + amount > limit:
			return Spend.REFUSED_ALLOWANCE
	return Spend.SPENT if treasury(faction).balance >= amount else Spend.REFUSED_FUNDS


## [param buyer] pays [param to] for cargo with their faction's money; it is tied up until
## the cargo is sold (free_cargo). In the faction's audit, as spend.
func buy_cargo(buyer: Character, to: Account, amount: int, reason: String) -> Spend:
	var faction := buyer.faction
	if faction == null:
		return Spend.REFUSED_NOT_MEMBER
	var result := may_buy_cargo(buyer, amount)
	if result == Spend.SPENT and not ledger.transfer(treasury(faction), to, amount, reason):
		result = Spend.REFUSED_FUNDS
	if result == Spend.SPENT:
		var key := _spent_key(buyer, faction)
		_tied[key] = _tied.get(key, 0) + amount
	_audit(faction.faction_id, wallet_of(buyer).id, to.id, amount, reason, StringName(Spend.keys()[result].to_lower()))
	return result


## Credits of their faction's money [param member] has tied up in cargo.
func tied_up_by(member: Character) -> int:
	return _tied.get(_spent_key(member, member.faction), 0) if member.faction else 0


## Cargo that player [param buyer_id] bought for [param cost] of faction [param faction_id]'s
## money was sold: it counts against their limit no more.
func free_cargo(faction_id: int, buyer_id: int, cost: int) -> void:
	var key := tied_key(faction_id, buyer_id)
	_tied[key] = _tied.get(key, 0) - cost
	if _tied[key] <= 0:
		_tied.erase(key)


## The key of player [param player_id]'s dealings with faction [param faction_id].
func tied_key(faction_id: int, player_id: int) -> String:
	return "%d:%d" % [faction_id, ledger.account(Account.Owner.PLAYER, player_id).id]


## The most [param buyer] can spend on cargo from their faction's treasury now; -1 when they may not.
func cargo_budget_left(buyer: Character) -> int:
	if may_buy_cargo(buyer, 0) in [Spend.REFUSED_NOT_MEMBER, Spend.REFUSED_RANK]:
		return -1
	var held := treasury(buyer.faction).balance
	if _is_leader(buyer, buyer.faction):
		return held
	return clampi(int(trade_terms(buyer.faction).cargo_limit) - tied_up_by(buyer), 0, held)


## [param wallet] made [param profit] on its own cargo: [param faction], theirs, takes its
## share. Nothing on a loss. Returns the credits paid.
func pay_share(wallet: Account, faction: Faction, profit: int) -> int:
	return _pay_percent(wallet, treasury(faction), profit, trade_terms(faction).share, _share_owed,
			"%d:%d" % [faction.faction_id, wallet.id], "share of trade profit")


## [param seller] made [param from] a [param profit] with [param faction]'s cargo: they get their cut.
func pay_cut(from: Account, faction: Faction, seller: Account, profit: int) -> int:
	return _pay_percent(from, seller, profit, trade_terms(faction).cut, _cut_owed,
			"%d:%d" % [faction.faction_id, seller.id], "cut of trade profit")


## Pays [param percent] of [param profit] in whole credits; the hundredths left stay in
## [param owed] under [param key] for next time.
func _pay_percent(from: Account, to: Account, profit: int, percent: int, owed: Dictionary, key: String,
		reason: String) -> int:
	if profit <= 0 or percent <= 0:
		return 0
	@warning_ignore("integer_division")
	var whole := profit / 100 * percent
	var parts: int = profit % 100 * percent + int(owed.get(key, 0))
	@warning_ignore("integer_division")
	var due := whole + parts / 100
	if due > 0 and not ledger.transfer(from, to, due, reason):
		return 0  # Only an account at the ledger's limit.
	owed[key] = parts % 100
	if owed[key] == 0:
		owed.erase(key)
	return due


## [param faction]'s spends waiting for its leader, oldest first (copies).
func pending(faction: Faction) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for r: Dictionary in _requests.values():
		if r.faction_id == faction.faction_id:
			list.append(r.duplicate())
	return list


## [param leader] approves waiting spend [param request_id]: the treasury pays
## it (outside the asker's allowance). False if they don't lead that faction,
## there is no such request, or the treasury can't pay (it keeps waiting).
func approve(leader: Character, request_id: int) -> bool:
	var r: Dictionary = _requests.get(request_id, {})
	if r.is_empty() or not _leads(leader, r.faction_id):
		return false
	var faction := leader.faction
	if not ledger.transfer(treasury(faction), ledger.get_account(r.to), r.amount, r.reason):
		return false
	_requests.erase(request_id)
	_audit(r.faction_id, r.wallet_id, r.to, r.amount, r.reason, &"approved")
	return true


## [param leader] turns down waiting spend [param request_id]. False if they
## don't lead that faction or there is no such request.
func deny(leader: Character, request_id: int) -> bool:
	var r: Dictionary = _requests.get(request_id, {})
	if r.is_empty() or not _leads(leader, r.faction_id):
		return false
	_requests.erase(request_id)
	_audit(r.faction_id, r.wallet_id, r.to, r.amount, r.reason, &"denied")
	return true


## Hands [param faction]'s audit (every spend its members tried) to
## [param done], if [param reader] leads it; an empty list for anyone else.
## A page at a time: the newest [param limit] rows (PAGE_MAX at most) before
## row [param before] (a seq; 0: the newest there are), oldest first. The next
## page back starts before the first row's seq.
##
## [param done] is called later, never before this returns: saved rows come
## from the world's database (history), read on its writer thread so the game
## never waits for the disk, and rows not saved yet are added from memory.
## Each: {"seq", "tick", "unix", "faction_id", "wallet_id", "to", "amount", "reason", "outcome"}.
func audit(reader: Character, faction: Faction, done: Callable, before := 0, limit := PAGE) -> void:
	var id := faction.faction_id
	if not _leads(reader, id):
		_answer(done, [])
		return
	var unsaved := _audits.filter(func(e: Dictionary) -> bool: return e.faction_id == id)
	_read("SELECT * FROM faction_audit WHERE faction_id = ? AND seq < ? ORDER BY seq DESC LIMIT ?",
			[[id]], _audit_saved_through, unsaved, before, limit, done)


## Like audit, for the treasury's statement: every credit that moved in or out
## of [param faction]'s treasury, whoever moved it (spends paid, stipends, tax,
## severance). Each: {"seq", "tick", "unix", "from", "to" (account IDs; from 0:
## new money), "amount", "reason"}.
func statement(reader: Character, faction: Faction, done: Callable, before := 0, limit := PAGE) -> void:
	if not _leads(reader, faction.faction_id):
		_answer(done, [])
		return
	var id := treasury(faction).id
	var unsaved := ledger.entries().filter(func(e: Dictionary) -> bool: return e.from == id or e.to == id)
	# One read per side, so each uses its index (an OR would scan the lot). No
	# transfer has one account on both sides, so none comes twice.
	_read("SELECT * FROM (SELECT * FROM transfers WHERE from_id = ? AND seq < ? ORDER BY seq DESC LIMIT ?) AS paid"
			+ " UNION ALL SELECT * FROM (SELECT * FROM transfers WHERE to_id = ? AND seq < ? ORDER BY seq DESC LIMIT ?)"
			+ " AS got ORDER BY seq DESC", [[id], [id]], ledger.saved_through(), unsaved, before, limit, done)


## A page of history: rows up to [param saved_through] by [param sql], then
## [param unsaved] ones. [param keys]: for each part of [param sql], its first
## bindings; the seq to stop before and the limit follow them.
func _read(sql: String, keys: Array, saved_through: int, unsaved: Array, before: int, limit: int,
		done: Callable) -> void:
	limit = clampi(limit, 1, PAGE_MAX)
	if before > 0:
		unsaved = unsaved.filter(func(e: Dictionary) -> bool: return e.seq < before)
	unsaved = unsaved.slice(-limit).map(func(e: Dictionary) -> Dictionary: return e.duplicate())
	if history == null or unsaved.size() == limit:
		_answer(done, unsaved)
		return
	# Up to saved_through only: a row can be in the database and still here,
	# until its save is known to be written.
	var stop := mini(before, saved_through + 1) if before > 0 else saved_through + 1
	var bindings := []
	for key: Array in keys:
		bindings.append_array(key + [stop, limit])
	history.query_later(sql, bindings, _merge_page.bind(unsaved, limit, done))


## The database's [param rows] (newest first), then [param unsaved] ones, to
## [param done]. Static: the economy may be gone when they come (a new world).
static func _merge_page(rows: Array[Dictionary], unsaved: Array, limit: int, done: Callable) -> void:
	var page: Array[Dictionary] = []
	for row in rows.slice(0, limit - unsaved.size()):
		row["to"] = row.to_id
		row.erase("to_id")
		if row.has("from_id"):
			row["from"] = row.from_id
			row.erase("from_id")
		if row.has("outcome"):
			row.outcome = StringName(row.outcome)
		page.append(row)
	page.reverse()
	page.append_array(unsaved)
	if done.is_valid():  # Whoever asked may be gone too.
		done.call(page)


static func _answer(done: Callable, rows: Array) -> void:
	var page: Array[Dictionary] = []
	page.assign(rows)
	done.call_deferred(page)


## The next ID each of its counters will hand out, for a save's id_counters.
## The history's too: its last rows may be archived, and no number comes twice.
func counters() -> Dictionary:
	return {"account": ledger.next_id(), "transfer": ledger.last_seq() + 1,
			"spend_request": _next_request, "faction_audit": _next_audit}


## The last rows of history known to be in the world's database (forget_saved).
func saved_marks() -> Dictionary:
	return {"transfer": ledger.saved_through(), "audit": _audit_saved_through}


## The last rows of history written so far, for forget_saved once a save made
## now is known to be in the database.
func history_marks() -> Dictionary:
	return {"transfer": ledger.last_seq(), "audit": _next_audit - 1}


## [param store] has every row of history up to [param marks] (history_marks):
## this forgets them, and reads them from there from now on.
func forget_saved(store: SaveStore, marks: Dictionary) -> void:
	history = store
	ledger.forget_saved(marks.transfer)
	_audits.assign(_audits.filter(func(e: Dictionary) -> bool: return e.seq > marks.audit))
	_audit_saved_through = maxi(_audit_saved_through, marks.audit)


## Server, once each economy period (driven by the economy tick; tests call it
## by hand): starts every member's allowance afresh. [param tied]: what
## the cargo that still exists ties up (CargoPayers.tied_up), so that lost cargo frees its
## buyer's limit; null leaves that as it is.
func run_period(factions: FactionRegistry, tied: Variant = null) -> void:
	for f in factions.all():
		_pay_stipend(f, factions)
		if f.parent_faction:
			_pay_up_to(treasury(f), treasury(f.parent_faction), _taxes.get(f.faction_id, 0), "tax")
	_spent.clear()
	if tied != null:
		_tied = tied


## [param child] is sent [param amount] credits each period, and
## more if needed to bring its treasury up to [param floor_balance] (an NPC faction's
## floor stipend). 0 and 0: none. [param giver] pays, as much as it has; null: the
## parent, whichever that is at the time. A period paid short isn't made up later.
func set_stipend(child: Faction, amount: int, floor_balance := 0, giver: Faction = null) -> void:
	if amount <= 0 and floor_balance <= 0:
		_stipends.erase(child.faction_id)
	else:
		_stipends[child.faction_id] = {"amount": maxi(amount, 0), "floor": maxi(floor_balance, 0),
				"from": giver.faction_id if giver else FactionRegistry.NO_FACTION}


## Server, on every boot: the scenario's stipend for [param child] (ScenarioFaction.stipend),
## [param amount] credits a period from [param giver]; 0: none. One it didn't have is paid at
## once, so a new world doesn't wait an hour for its first. After that the amount may change,
## but it is paid only by run_period.
##
## That it has a stipend is the record that the first was paid: both happen in this one call,
## so no save comes between them, and a world saved before the stipend existed gets its first
## when it is next continued.
func open_stipend(child: Faction, amount: int, giver: Faction, factions: FactionRegistry) -> void:
	var is_new := not _stipends.has(child.faction_id)
	set_stipend(child, amount, 0, giver)
	if is_new:
		_pay_stipend(child, factions)


func _pay_stipend(child: Faction, factions: FactionRegistry) -> void:
	var stipend: Dictionary = _stipends.get(child.faction_id, {})
	if stipend.is_empty():
		return
	var giver := child.parent_faction if stipend.from == FactionRegistry.NO_FACTION \
			else factions.get_by_id(stipend.from)
	if giver == null:
		return
	_pay_up_to(treasury(giver), treasury(child), stipend.amount, "stipend")
	_pay_up_to(treasury(giver), treasury(child), stipend.floor - treasury(child).balance, "stipend floor")


## [param child] sends [param amount] credits up to its parent each period.
func set_tax(child: Faction, amount: int) -> void:
	if amount <= 0:
		_taxes.erase(child.faction_id)
	else:
		_taxes[child.faction_id] = amount


## [param faction] pays members who leave [param per_rank_hour] credits for
## each rank step (the lowest rank is one step) and hour of online service:
## military severance. 0: none.
func set_severance(faction: Faction, per_rank_hour: int) -> void:
	if per_rank_hour <= 0:
		_severance.erase(faction.faction_id)
	else:
		_severance[faction.faction_id] = per_rank_hour


## Server: [param c] served their faction [param seconds] more online (the
## economy tick adds it for players who are connected; tests call it by hand).
func add_service(c: Character, seconds: int) -> void:
	if c.faction_id == FactionRegistry.NO_FACTION or seconds <= 0:
		return
	var key := "%d:%d" % [c.faction_id, wallet_of(c).id]
	_service[key] = _service.get(key, 0) + seconds


## Seconds [param c] has served their faction online (add_service).
func service_of(c: Character) -> int:
	return _service.get("%d:%d" % [c.faction_id, wallet_of(c).id], 0)


## Server: [param c] leaves their faction. Their wallet stays theirs, and
## everything the faction owns stays with it; a faction with severance pays
## them (rank steps x hours served x rate, as much as its treasury holds).
## Their service there ends, their waiting requests are withdrawn, and a
## leader leads no more. Returns the
## severance paid.
func leave_faction(c: Character) -> int:
	var faction := c.faction
	if faction == null:
		return 0
	var key := "%d:%d" % [faction.faction_id, wallet_of(c).id]
	var served: int = _service.get(key, 0)
	_service.erase(key)
	var wallet_id := wallet_of(c).id
	for r: Dictionary in _requests.values():
		if r.faction_id == faction.faction_id and r.wallet_id == wallet_id:
			_requests.erase(r.id)
			_audit(r.faction_id, r.wallet_id, r.to, r.amount, r.reason, &"withdrawn")
	var owed: int = (c.rank + 1) * _severance.get(faction.faction_id, 0) * served / 3600
	var paid := mini(owed, treasury(faction).balance)
	ledger.transfer(treasury(faction), wallet_of(c), paid, "severance")
	faction.remove_member(c)
	return paid


## Pays [param amount], or all [param from] has if less; nothing for under 1.
func _pay_up_to(from: Account, to: Account, amount: int, reason: String) -> void:
	ledger.transfer(from, to, mini(amount, from.balance), reason)


func _is_leader(c: Character, faction: Faction) -> bool:
	return faction.led_by(c)


## Whether [param c] is in, and leads, faction [param faction_id].
func _leads(c: Character, faction_id: int) -> bool:
	return c.faction_id == faction_id and c.faction != null and _is_leader(c, c.faction)


func _audit(faction_id: int, wallet_id: int, to_id: int, amount: int, reason: String,
		outcome: StringName) -> void:
	_audits.append({"seq": _next_audit, "tick": NetworkTime.tick, "unix": int(ledger.clock.call()),
			"faction_id": faction_id, "wallet_id": wallet_id, "to": to_id, "amount": amount,
			"reason": reason, "outcome": outcome})
	_next_audit += 1


## Plain data for a save: the ledger and every faction rule, allowance spent,
## waiting request, service time, and the audit since the last one.
func to_data() -> Dictionary:
	return {
		"ledger": ledger.to_data(),
		"rules": _rules.duplicate(true),
		"spent": _spent.duplicate(),
		"requests": _requests.duplicate(true),
		"next_request": _next_request,
		"audits": _audits.duplicate(true),
		"next_audit": _next_audit,
		"audit_saved_through": _audit_saved_through,
		"stipends": _stipends.duplicate(true),
		"taxes": _taxes.duplicate(),
		"severance": _severance.duplicate(),
		"service": _service.duplicate(),
		"trade_terms": _trade_terms.duplicate(true),
		"tied": _tied.duplicate(),
		"share_owed": _share_owed.duplicate(),
		"cut_owed": _cut_owed.duplicate(),
	}


## An economy from [method to_data] output.
static func from_data(data: Dictionary) -> Economy:
	var e := Economy.new()
	e.ledger = Ledger.from_data(data.get("ledger", {}))
	e._rules = data.get("rules", {}).duplicate(true)
	e._spent = data.get("spent", {}).duplicate()
	e._requests = data.get("requests", {}).duplicate(true)
	e._next_request = data.get("next_request", 1)
	for id: int in e._requests:
		e._next_request = maxi(e._next_request, id + 1)
	e._audits.assign(data.get("audits", []).duplicate(true))
	e._next_audit = data.get("next_audit", 1)
	for row: Dictionary in e._audits:
		e._next_audit = maxi(e._next_audit, row.seq + 1)
	e._audit_saved_through = data.get("audit_saved_through", 0)
	e._stipends = data.get("stipends", {}).duplicate(true)
	e._taxes = data.get("taxes", {}).duplicate()
	e._severance = data.get("severance", {}).duplicate()
	e._service = data.get("service", {}).duplicate()
	e._trade_terms = data.get("trade_terms", {}).duplicate(true)
	e._tied = data.get("tied", {}).duplicate()
	e._share_owed = data.get("share_owed", {}).duplicate()
	e._cut_owed = data.get("cut_owed", {}).duplicate()
	return e
