class_name Ledger
extends RefCounted
## Every account in one world and every movement of credits between them
## (economy). Money only moves by transfer (both sides logged), enters by
## mint (the world's money source: scenario start, arriving ships) and leaves
## by sink (to 0). Server
## only; part of WorldState through Economy, so saves keep it.

## No balance goes past this (int64): adding more would wrap negative.
const MAX_BALANCE := 9_223_372_036_854_775_807

var _accounts := {}  # id -> Account
var _by_owner := {}  # "kind:id:fund" -> Account
## Movements the world's save doesn't have yet (all of them, in a world that is
## never saved): {"seq", "tick", "unix", "from", "to", "amount", "reason"}. The
## rest are in its database (EconomySave), up to seq _saved_through.
var _entries: Array[Dictionary] = []
var _next_id := 1
var _next_seq := 1
var _saved_through := 0
## Real time, in Unix seconds, each movement is stamped with; tests set their own.
var clock := Time.get_unix_time_from_system


## The account of [param owner_id] (an [enum Account.Owner] of
## [param kind]), opened empty the first time it is asked for.
func account(kind: Account.Owner, owner_id: int, fund := &"") -> Account:
	var key := _key(kind, owner_id, fund)
	if not _by_owner.has(key):
		var a := Account.new()
		a.owner_kind = kind
		a.owner_id = owner_id
		a.fund = fund
		a.id = _next_id
		_next_id += 1
		_add(a)
	return _by_owner[key]


## Whether that account has been opened (account).
func has_account(kind: Account.Owner, owner_id: int, fund := &"") -> bool:
	return _by_owner.has(_key(kind, owner_id, fund))


## Opens that account with [param amount] new credits: a world's starting money.
## One already open is left as it is, so it is only ever given once.
func open_with(kind: Account.Owner, owner_id: int, amount: int, fund := &"") -> void:
	if not has_account(kind, owner_id, fund):
		mint(account(kind, owner_id, fund), amount, "starting money")


## The account with [param id], or null.
func get_account(id: int) -> Account:
	return _accounts.get(id)


## Closes [param a], which must be empty: an escrow whose objective is over, so
## a long game doesn't keep one for each. Its movements stay in the history and
## its ID is never reused.
func close(a: Account) -> void:
	if a.balance != 0:
		push_error("Ledger: account %d still holds %d credits" % [a.id, a.balance])
		return
	_accounts.erase(a.id)
	_by_owner.erase(_key(a.owner_kind, a.owner_id, a.fund))


## Adds [param amount] new credits to [param to]: money entering the world.
## Logged with from = 0. False for an amount under 1 or one that would pass
## MAX_BALANCE.
func mint(to: Account, amount: int, reason: String) -> bool:
	if amount < 1 or to.balance > MAX_BALANCE - amount:
		return false
	to.balance += amount
	_log(0, to.id, amount, reason)
	return true


## Takes [param amount] credits out of [param from] and out of the world: a
## sink (hangar replacements and repairs, #48, until ships are built by
## someone paid for it). Logged with to = 0. False, and nothing moves, for an
## amount under 1 or more than [param from] has.
func sink(from: Account, amount: int, reason: String) -> bool:
	if amount < 1 or from.balance < amount:
		return false
	from.balance -= amount
	_log(from.id, 0, amount, reason)
	return true


## Moves [param amount] credits from [param from] to [param to] and logs it.
## False, and nothing moves, for an amount under 1, the same account on both
## sides, more than [param from] has, or one that would take [param to] past
## MAX_BALANCE.
func transfer(from: Account, to: Account, amount: int, reason: String) -> bool:
	if amount < 1 or from == to or from.balance < amount or to.balance > MAX_BALANCE - amount:
		return false
	from.balance -= amount
	to.balance += amount
	_log(from.id, to.id, amount, reason)
	return true


## The movements logged and not yet known to be in the world's save, oldest
## first (copies). Economy.statement reads the whole history.
func entries() -> Array[Dictionary]:
	var copy: Array[Dictionary] = []
	for e in _entries:
		copy.append(e.duplicate())
	return copy


## The next account ID to be handed out.
func next_id() -> int:
	return _next_id


## The last movement logged; 0 for none.
func last_seq() -> int:
	return _next_seq - 1


## The last movement known to be in the world's save; 0 for none.
func saved_through() -> int:
	return _saved_through


## The world's save has every movement up to [param seq]: this forgets them.
func forget_saved(seq: int) -> void:
	_entries.assign(_entries.filter(func(e: Dictionary) -> bool: return e.seq > seq))
	_saved_through = maxi(_saved_through, seq)


## Plain data for a save: every account and the movements since the last one.
func to_data() -> Dictionary:
	var accounts: Array[Dictionary] = []
	for a: Account in _accounts.values():
		accounts.append(a.to_data())
	return {"next_id": _next_id, "next_seq": _next_seq, "saved_through": _saved_through,
			"accounts": accounts, "entries": entries()}


## A ledger from [method to_data] output; account IDs are kept.
static func from_data(data: Dictionary) -> Ledger:
	var ledger := Ledger.new()
	for entry: Dictionary in data.get("accounts", []):
		var a := Account.from_data(entry)
		ledger._add(a)
		ledger._next_id = maxi(ledger._next_id, a.id + 1)
	ledger._next_id = maxi(ledger._next_id, int(data.get("next_id", 1)))
	for e: Dictionary in data.get("entries", []):
		ledger._entries.append(e.duplicate())
		ledger._next_seq = maxi(ledger._next_seq, e.seq + 1)
	ledger._next_seq = maxi(ledger._next_seq, int(data.get("next_seq", 1)))
	ledger._saved_through = data.get("saved_through", 0)
	return ledger


func _log(from_id: int, to_id: int, amount: int, reason: String) -> void:
	_entries.append({"seq": _next_seq, "tick": NetworkTime.tick, "unix": int(clock.call()),
			"from": from_id, "to": to_id, "amount": amount, "reason": reason})
	_next_seq += 1


func _add(a: Account) -> void:
	_accounts[a.id] = a
	_by_owner[_key(a.owner_kind, a.owner_id, a.fund)] = a


static func _key(kind: int, owner_id: int, fund: StringName) -> String:
	return "%d:%d:%s" % [kind, owner_id, fund]
