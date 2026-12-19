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
## &"approved" or &"denied". Only its leader reads it (audit).
var _audits := {}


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
## Every try goes in the faction's audit.
func spend(spender: Character, to: Account, amount: int, reason: String,
		faction: Faction = null) -> Spend:
	if faction == null:
		faction = spender.faction
	if faction == null:
		return Spend.REFUSED_NOT_MEMBER
	var result := _try_spend(spender, faction, to, amount, reason)
	_audit(faction.faction_id, wallet_of(spender).id, to.id, amount, reason,
			StringName(Spend.keys()[result].to_lower()))
	return result


func _try_spend(spender: Character, faction: Faction, to: Account, amount: int,
		reason: String) -> Spend:
	if spender.faction_id != faction.faction_id:
		return Spend.REFUSED_NOT_MEMBER
	var key := "%d:%d" % [faction.faction_id, wallet_of(spender).id]
	var leader := _is_leader(spender, faction)
	if not leader:
		var rules: Dictionary = _rules.get(faction.faction_id, {})
		if rules.is_empty() or spender.rank < rules.min_rank:
			return Spend.REFUSED_RANK
		if amount > rules.approval_over:
			_requests[_next_request] = {"id": _next_request, "faction_id": faction.faction_id,
					"wallet_id": wallet_of(spender).id, "to": to.id, "amount": amount,
					"reason": reason}
			_next_request += 1
			return Spend.NEEDS_APPROVAL
		if _spent.get(key, 0) + amount > rules.allowance:
			return Spend.REFUSED_ALLOWANCE
	if not ledger.transfer(treasury(faction), to, amount, reason):
		return Spend.REFUSED_FUNDS
	if not leader:
		_spent[key] = _spent.get(key, 0) + amount
	return Spend.SPENT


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
func run_period(_factions: FactionRegistry) -> void:
	_spent.clear()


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
