class_name Ledger
extends RefCounted
## Every account in one world and every movement of credits between them
## (economy). Money only moves by transfer (both sides logged) or enters by
## mint (the world's money source: scenario start, later planets). Server
## only; part of WorldState through Economy, so saves keep it.

## No balance goes past this (int64): adding more would wrap negative.
const MAX_BALANCE := 9_223_372_036_854_775_807

var _accounts := {}  # id -> Account
var _by_owner := {}  # "kind:id:fund" -> Account
var _entries: Array[Dictionary] = []  # {"seq", "from", "to", "amount", "reason"}
var _next_id := 1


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


## Adds [param amount] new credits to [param to]: money entering the world.
## Logged with from = 0. False for an amount under 1 or one that would pass
## MAX_BALANCE.
func mint(to: Account, amount: int, reason: String) -> bool:
	if amount < 1 or to.balance > MAX_BALANCE - amount:
		return false
	to.balance += amount
	_log(0, to.id, amount, reason)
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


## Every logged movement, oldest first (copies).
func entries() -> Array[Dictionary]:
	var copy: Array[Dictionary] = []
	for e in _entries:
		copy.append(e.duplicate())
	return copy


## Plain data for a save: every account and the whole log.
func to_data() -> Dictionary:
	var accounts: Array[Dictionary] = []
	for a: Account in _accounts.values():
		accounts.append(a.to_data())
	return {"next_id": _next_id, "accounts": accounts, "entries": entries()}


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
	return ledger


func _log(from_id: int, to_id: int, amount: int, reason: String) -> void:
	_entries.append({"seq": _entries.size() + 1, "from": from_id, "to": to_id,
			"amount": amount, "reason": reason})


func _add(a: Account) -> void:
	_accounts[a.id] = a
	_by_owner[_key(a.owner_kind, a.owner_id, a.fund)] = a


static func _key(kind: int, owner_id: int, fund: StringName) -> String:
	return "%d:%d:%s" % [kind, owner_id, fund]
