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
## Faction ID -> its audit: every spend tried, approved or denied, oldest first:
## {"wallet_id" (who spent or asked), "to", "amount", "reason", "outcome"}.
## The outcome is a Spend name in lower case (&"spent", &"refused_rank", ...),
## &"approved", &"denied" or &"withdrawn" (the asker left). Only its leader reads it (audit).
var _audits := {}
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
## parent's (or a child's) directly; money moves between them by stipend and
## tax (run_period).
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


## [param faction]'s audit, oldest first (copies), for [param reader] if they
## lead it; empty for anyone else.
func audit(reader: Character, faction: Faction) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	if _leads(reader, faction.faction_id):
		for e: Dictionary in _audits.get(faction.faction_id, []):
			list.append(e.duplicate())
	return list


## Server, once each economy period (driven by the economy tick; tests call it
## by hand): starts every member's allowance afresh.
func run_period(factions: FactionRegistry) -> void:
	for f in factions.all():
		var parent := f.parent_faction
		if parent == null:
			continue
		var stipend: Dictionary = _stipends.get(f.faction_id, {})
		if not stipend.is_empty():
			_pay_up_to(treasury(parent), treasury(f), stipend.amount, "stipend")
			var short: int = stipend.floor - treasury(f).balance
			_pay_up_to(treasury(parent), treasury(f), short, "stipend floor")
		_pay_up_to(treasury(f), treasury(parent), _taxes.get(f.faction_id, 0), "tax")
	_spent.clear()


## [param child]'s parent sends it [param amount] credits each period, and
## more if needed to bring its treasury up to [param floor_balance] (an NPC faction's
## floor stipend). 0 and 0: none.
func set_stipend(child: Faction, amount: int, floor_balance := 0) -> void:
	if amount <= 0 and floor_balance <= 0:
		_stipends.erase(child.faction_id)
	else:
		_stipends[child.faction_id] = {"amount": maxi(amount, 0), "floor": maxi(floor_balance, 0)}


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
	if _is_leader(c, faction):
		faction.leader_id = 0
	faction.remove_member(c)
	return paid


## Pays [param amount], or all [param from] has if less; nothing for under 1.
func _pay_up_to(from: Account, to: Account, amount: int, reason: String) -> void:
	ledger.transfer(from, to, mini(amount, from.balance), reason)


func _is_leader(c: Character, faction: Faction) -> bool:
	return faction.leader_id != 0 and faction.leader_id == c.pilot_id


## Whether [param c] is in, and leads, faction [param faction_id].
func _leads(c: Character, faction_id: int) -> bool:
	return c.faction_id == faction_id and c.faction != null and _is_leader(c, c.faction)


func _audit(faction_id: int, wallet_id: int, to_id: int, amount: int, reason: String,
		outcome: StringName) -> void:
	if not _audits.has(faction_id):
		_audits[faction_id] = []
	_audits[faction_id].append({"wallet_id": wallet_id, "to": to_id, "amount": amount,
			"reason": reason, "outcome": outcome})


## Plain data for a save: the ledger and every faction rule, allowance spent,
## waiting request, audit and service time.
func to_data() -> Dictionary:
	return {
		"ledger": ledger.to_data(),
		"rules": _rules.duplicate(true),
		"spent": _spent.duplicate(),
		"requests": _requests.duplicate(true),
		"next_request": _next_request,
		"audits": _audits.duplicate(true),
		"stipends": _stipends.duplicate(true),
		"taxes": _taxes.duplicate(),
		"severance": _severance.duplicate(),
		"service": _service.duplicate(),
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
	e._audits = data.get("audits", {}).duplicate(true)
	e._stipends = data.get("stipends", {}).duplicate(true)
	e._taxes = data.get("taxes", {}).duplicate()
	e._severance = data.get("severance", {}).duplicate()
	e._service = data.get("service", {}).duplicate()
	return e
