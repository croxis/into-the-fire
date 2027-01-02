class_name ObjectiveBoard
extends RefCounted
## Server: a world's objectives, how orders pass down a chain of command.
## Issuers post objectives (slots any eligible character may claim; filled
## once every slot is claimed) or assign them to one character. Characters
## claim, release, and the issuer completes or cancels. Part of WorldState, so
## saves keep it; it knows pilots and factions by ID only and needs no nodes.
##
## Every claim is checked here: when players can claim (they will send an
## objective ID), nothing they send is trusted.
##
## Rewards (economy slice 6, #34): the reward moves into an escrow account of
## the objective's own (Account.Owner.ESCROW) when it is posted, so a poster
## can't promise money and then spend it. Completed, it is shared by those who
## claimed it; a goods contract pays whoever delivers, unit by unit (deliver).
## Whatever is left when it is over goes back to the account it came from.

## The postings a carrier's own air group may claim whatever their faction (_in_scope).
const AIR_GROUP_TYPES: Array[Objective.Type] = [Objective.Type.PATROL, Objective.Type.INTERCEPT,
		Objective.Type.HYPERSPACE_PATROL, Objective.Type.REINFORCE, Objective.Type.ESCORT,
		Objective.Type.RAID, Objective.Type.SCOUT, Objective.Type.LED_WING,
		Objective.Type.WING_MISSION]

## Emitted whenever [param objective] is posted, assigned or changes state or
## claims. One that is over has already left the board.
signal changed(objective: Objective)

## Where objective IDs come from (WorldState keeps this the world's own).
var ids: WorldIds
## The world it belongs to, for rewards: its economy, and its pilots. Weak: the
## world holds the board. Null for a board of its own (tests): no rewards. Only
## the server posts or ends objectives, so a client's mirror never pays one.
var world: WeakRef

var _objectives := {}  # id -> Objective, in creation order; only those not over.
# Pilot ID -> their claimed_by list, kept until any claim changes or an objective
# comes or goes. Everything that does so is in this class and calls _claims_changed
# before it tells anyone: change an Objective's claims nowhere else.
var _claimed := {}
var _contracts := {}  # Server: the goods contracts among them; markets ask each network frame.


func _init(world_ids: WorldIds) -> void:
	ids = world_ids


## Posts an objective with [param slots] for any character on
## [param faction_id]'s side, or a side below it, to claim.
func post(type: Objective.Type, issuer_id: int, faction_id: int, slots: int, params: Dictionary,
		description: String) -> Objective:
	var o := _make(type, issuer_id, faction_id, params, description)
	o.audience = Objective.Audience.POSTED
	o.slots = maxi(1, slots)
	return _add(o)


## Gives an objective to the one character [param assignee_id].
func assign(type: Objective.Type, issuer_id: int, assignee_id: int, faction_id: int,
		params: Dictionary, description: String) -> Objective:
	var o := _make(type, issuer_id, faction_id, params, description)
	o.audience = Objective.Audience.ASSIGNED
	o.assignee_id = assignee_id
	o.slots = 1
	return _add(o)


## Posts an objective that pays [param reward] credits from [param payer],
## taken now, to those who claimed it when it is completed. With
## [param to_outsiders], mercenary work: any side it isn't at war with may claim it.
## Null, and nothing posted, for no reward or one [param payer] can't cover.
func post_rewarded(type: Objective.Type, issuer_id: int, faction_id: int, slots: int, params: Dictionary,
		description: String, payer: Account, reward: int, to_outsiders := false) -> Objective:
	if payer == null or reward < 1 or payer.balance < reward:
		return null
	var o := _make(type, issuer_id, faction_id, params, description)
	o.slots = maxi(1, slots)
	o.open_to_outsiders = to_outsiders
	return _add_rewarded(o, payer, reward, reward)


## Posts a goods contract (a faction's trade run, a station's shortage):
## [param units] of [param good_id] to station [param station_id], paying
## [param per_unit] credits from [param payer] for each as it is delivered, on
## top of what the station's market pays. Nobody claims it: anyone it is open
## to may deliver, several at once. It ends at [param expires_tick] at the
## latest (owner, 2026-12-22), so a station lost or no longer reached doesn't
## hold the money for good. Null as post_rewarded.
func post_delivery(issuer_id: int, faction_id: int, station_id: int, good_id: StringName, units: int,
		per_unit: int, payer: Account, description: String, expires_tick: int) -> Objective:
	if payer == null or units < 1 or per_unit < 1 or payer.balance / per_unit < units:
		return null
	var o := _make(Objective.Type.TRADE, issuer_id, faction_id, {"good": good_id, "station_id": station_id},
			description)
	o.units = units
	o.expires_tick = expires_tick
	return _add_rewarded(o, payer, per_unit, units * per_unit)


## [param count] units of [param good_id] were sold to station
## [param station_id] by someone of [param faction]: the contracts that want
## them, oldest first, pay [param to]. Returns the credits paid.
func deliver(station_id: int, good_id: StringName, count: int, faction: Faction, registry: FactionRegistry,
		to: Account, cover: Faction = null) -> int:
	var paid := 0
	for o in contracts_for(station_id, good_id):
		var taken := mini(count, o.units_left())
		if taken < 1 or not _in_scope(o, faction, registry, 0, cover):
			continue
		var amount := taken * o.reward
		if not _ledger().transfer(_escrow(o), to, amount, "delivered %d %s" % [taken, good_id]):
			continue  # Only a wallet at the ledger's limit: not counted, so not lost.
		o.delivered += taken
		count -= taken
		paid += amount
		if o.units_left() == 0:
			complete(o.id)
		else:
			changed.emit(o)
	return paid


## What deliver would pay for [param count] units of [param good_id] sold to station
## [param station_id], from what this board knows: a client's has only the open ones it was sent.
func reward_for(station_id: int, good_id: StringName, count: int, faction: Faction,
		registry: FactionRegistry, cover: Faction = null) -> int:
	var wanted: Array[Objective] = []
	for o: Objective in _objectives.values():
		if o.is_contract() and not o.is_closed() and o.params.get("station_id") == station_id \
				and o.params.get("good") == good_id and _in_scope(o, faction, registry, 0, cover):
			wanted.append(o)
	wanted.sort_custom(func(a: Objective, b: Objective) -> bool: return a.id < b.id)
	var paid := 0
	for o in wanted:
		var taken := clampi(count, 0, o.units_left())
		count -= taken
		paid += taken * o.reward
	return paid


## The goods contracts out for [param good_id] at station [param station_id],
## oldest first.
func contracts_for(station_id: int, good_id: StringName) -> Array[Objective]:
	var out: Array[Objective] = []
	for o: Objective in _contracts.values():
		if o.params.get("station_id") == station_id and o.params.get("good") == good_id:
			out.append(o)
	return out


## Client mirror: takes or updates an objective the server sent
## (Objective.to_data). Never on the server's own board.
func apply(data: Dictionary) -> void:
	var o := Objective.from_data(data)
	_objectives[o.id] = o
	_claims_changed()
	changed.emit(o)


## Client mirror: drops objective [param id] (the server says it no longer
## concerns this player).
func forget(id: int) -> void:
	_objectives.erase(id)
	_claims_changed()


## Every objective on the board (none over), in creation order: for a save.
func all() -> Array[Objective]:
	var out: Array[Objective] = []
	out.assign(_objectives.values())
	return out


## Server: a board holding [param objectives] (a save's), IDs as they were,
## its new IDs from [param world_ids].
static func restored(world_ids: WorldIds, objectives: Array[Objective]) -> ObjectiveBoard:
	var board := ObjectiveBoard.new(world_ids)
	for o in objectives:
		board._add(o)
	return board


func get_objective(id: int) -> Objective:
	return _objectives.get(id)


func size() -> int:
	return _objectives.size()


## Why [param pilot_id], whose faction is [param pilot_faction], may not claim
## objective [param id], or "" when the claim is made. [param by_player]: a player
## asked for it themselves (WorldReplicator.claim_for_peer); without it, one for
## players only (Objective.is_for_players) is refused, and with it, another
## station's patrol (_is_patrol_elsewhere).
func claim(id: int, pilot_id: int, pilot_faction: Faction, registry: FactionRegistry,
		carrier_id := 0, by_player := false) -> String:
	var o := get_objective(id)
	if o == null:
		return "no objective %d" % id
	if o.is_closed():
		return "objective %d is %s" % [id, Objective.State.keys()[o.state].to_lower()]
	if pilot_id in o.claims:
		return "already claimed"
	if o.is_for_players() and not by_player:
		return "for players only"
	if by_player and o.params.get("npcs_only", false):
		return "for NPCs only"
	if o.is_contract():
		return "nobody claims a goods contract: deliver the goods"
	if o.audience == Objective.Audience.ASSIGNED:
		if pilot_id != o.assignee_id:
			return "assigned to someone else"
	elif not _in_scope(o, pilot_faction, registry, carrier_id):
		return "not for that side"
	elif by_player and _is_patrol_elsewhere(o, carrier_id):
		return "only for pilots based there"
	if o.open_slots() == 0:
		return "no slot left"
	o.claims.append(pilot_id)
	_claims_changed()
	_update_state(o)
	changed.emit(o)
	return ""


## [param pilot_id] gives up objective [param id] (or can no longer do it:
## dead, logged out). A filled posting opens again.
func release(id: int, pilot_id: int) -> void:
	var o := get_objective(id)
	if o == null or not pilot_id in o.claims:
		return
	o.claims.erase(pilot_id)
	_claims_changed()
	_reopened(o)
	_update_state(o)
	Log.log(["Pilot ", pilot_id, " releases ", o], Log.MessageType.INFO)
	changed.emit(o)


## Releases everything [param pilot_id] has claimed.
func release_all(pilot_id: int) -> void:
	for o in claimed_by(pilot_id):
		release(o.id, pilot_id)


## Changes how many characters posting [param id] wants (never fewer than have
## claimed it).
func set_slots(id: int, slots: int) -> void:
	var o := get_objective(id)
	if o == null or o.is_closed():
		return
	var before := o.slots
	o.slots = maxi(maxi(1, slots), o.claims.size())
	if o.slots > before:
		_reopened(o)
	_update_state(o)
	changed.emit(o)


## Merges [param changes] into objective [param id]'s params (an intercept's
## contact seen somewhere new).
func set_params(id: int, changes: Dictionary) -> void:
	var o := get_objective(id)
	if o == null or o.is_closed():
		return
	o.params.merge(changes.duplicate(true), true)
	changed.emit(o)


func complete(id: int) -> void:
	_close(id, Objective.State.COMPLETED)


func cancel(id: int) -> void:
	_close(id, Objective.State.CANCELLED)


## Expires every objective whose expires_tick has come by [param tick].
func expire(tick: int) -> void:
	for o: Objective in _objectives.values():
		if o.expires_tick > 0 and tick >= o.expires_tick and not o.is_closed():
			_close(o.id, Objective.State.EXPIRED)


## The postings a character on [param faction]'s side could claim now. [param cover]:
## the faction they pass for (Character.cover_faction), or null. [param by_player]: a
## player's, without what claim would refuse them.
func open_for(faction: Faction, registry: FactionRegistry, carrier_id := 0,
		cover: Faction = null, by_player := false) -> Array[Objective]:
	var out: Array[Objective] = []
	for o: Objective in _objectives.values():
		if o.audience == Objective.Audience.POSTED and o.state == Objective.State.OPEN \
				and _in_scope(o, faction, registry, carrier_id, cover) \
				and not (by_player and (_is_patrol_elsewhere(o, carrier_id) or o.params.get("npcs_only", false))):
			out.append(o)
	return out


## The objectives assigned to [param pilot_id] that are not over.
func assigned_to(pilot_id: int) -> Array[Objective]:
	return _where(func(o: Objective) -> bool:
			return o.audience == Objective.Audience.ASSIGNED and o.assignee_id == pilot_id \
				and not o.is_closed())


## The objectives [param pilot_id] has claimed that are not over, oldest first. The
## list is the caller's own.
func claimed_by(pilot_id: int) -> Array[Objective]:
	if not _claimed.has(pilot_id):
		_claimed[pilot_id] = _where(func(o: Objective) -> bool: return pilot_id in o.claims and not o.is_closed())
	return (_claimed[pilot_id] as Array[Objective]).duplicate()


func _claims_changed() -> void:
	_claimed.clear()


## The objectives [param issuer_id] issued that are not over.
func issued_by(issuer_id: int) -> Array[Objective]:
	return _where(func(o: Objective) -> bool: return o.issuer_id == issuer_id and not o.is_closed())


func _make(type: Objective.Type, issuer_id: int, faction_id: int, params: Dictionary,
		description: String) -> Objective:
	var o := Objective.new()
	o.id = ids.next_objective()
	o.type = type
	o.issuer_id = issuer_id
	o.faction_id = faction_id
	o.params = params.duplicate(true)
	o.description = description
	return o


func _add(o: Objective) -> Objective:
	o.posted_tick = NetworkTime.tick
	_objectives[o.id] = o
	if o.is_contract():
		_contracts[o.id] = o
	_claims_changed()
	changed.emit(o)
	return o


## Ends objective [param id] and takes it off the board, so a long-running
## server doesn't keep every order it ever gave. Whoever still holds the
## Objective sees its state; its ID finds nothing from here on.
func _close(id: int, state: Objective.State) -> void:
	var o := get_objective(id)
	if o == null or o.is_closed():
		return
	o.state = state
	_objectives.erase(id)
	_contracts.erase(id)
	_claims_changed()
	if o.reward > 0:
		_settle(o)
	changed.emit(o)
	var state_of_world: WorldState = world.get_ref() if world else null
	if state_of_world:
		state_of_world.objective_closed.emit(id, state)


## Puts [param held] credits of [param payer]'s in [param o]'s escrow and posts it.
func _add_rewarded(o: Objective, payer: Account, reward: int, held: int) -> Objective:
	o.reward = reward
	o.payer_account_id = payer.id
	if not _ledger().transfer(payer, _escrow(o), held, "reward held: %s" % o.description):
		return null
	return _add(o)


## [param o] is over: pays its reward if it was earned, gives back the rest,
## and closes its escrow.
func _settle(o: Objective) -> void:
	var escrow := _escrow(o)
	if o.state == Objective.State.COMPLETED and not o.is_contract():
		var payees: Array[int] = o.claims.duplicate()
		if payees.is_empty() and o.audience == Objective.Audience.ASSIGNED:
			payees = [o.assignee_id]
		payees = payees.filter(_is_here)  # A dead claimant's share goes to the others.
		# Whole credits: what doesn't divide goes one each to the first to claim.
		for i in payees.size():
			var share := o.reward / payees.size() + (1 if i < o.reward % payees.size() else 0)
			if share > 0:
				_ledger().transfer(escrow, _wallet_of(payees[i]), share, "reward: %s" % o.description)
	if escrow.balance > 0:
		var payer := _ledger().get_account(o.payer_account_id)
		if payer == null or not _ledger().transfer(escrow, payer, escrow.balance, "reward returned: %s" % o.description):
			push_error("ObjectiveBoard: nobody to return %d credits of %s to" % [escrow.balance, o])
			return
	_ledger().close(escrow)


func _escrow(o: Objective) -> Account:
	return _ledger().account(Account.Owner.ESCROW, o.id)


## Whether pilot [param pilot_id] is in the world to be paid. Everyone is, for
## records with no world to look in (WorldState.find_pilot not set).
func _is_here(pilot_id: int) -> bool:
	var find: Callable = (world.get_ref() as WorldState).find_pilot
	return not find.is_valid() or find.call(pilot_id) != null


## Where pilot [param pilot_id] is paid: a player's wallet (by player), an
## NPC's own account.
func _wallet_of(pilot_id: int) -> Account:
	var state: WorldState = world.get_ref()
	var c: Character = state.find_pilot.call(pilot_id) if state.find_pilot.is_valid() else null
	return state.economy.wallet_of(c) if c else _ledger().account(Account.Owner.CHARACTER, pilot_id)


func _ledger() -> Ledger:
	return (world.get_ref() as WorldState).economy.ledger


## A slot of [param o] has just come free: the players get the first chance at
## it again (CrewOrders.PLAYERS_FIRST_SECONDS).
static func _reopened(o: Objective) -> void:
	o.posted_tick = NetworkTime.tick


static func _update_state(o: Objective) -> void:
	o.state = Objective.State.FILLED if o.open_slots() == 0 else Objective.State.OPEN


## Whether a pilot of [param faction] may have [param o] now, as when they claimed it; one given to them, always.
func is_for(o: Objective, faction: Faction, registry: FactionRegistry, carrier_id := 0) -> bool:
	return o.audience == Objective.Audience.ASSIGNED or _in_scope(o, faction, registry, carrier_id)


## Whether [param faction] is the objective's side or below it; for one open to
## outsiders, whether they aren't at war (short of that, the station itself refuses whom it
## would attack where it is). A patrol or intercept a
## carrier posts is also its own air group's, whatever their faction, unless
## at war: [param carrier_id] is the carrier whose air group the pilot is in
## (Character.wing_carrier_id, set by the server; 0: none). Owner, 2026-12-22:
## a Jovian station's Earthforce pilots fly its patrols. A pilot under a
## [param cover] is an outsider of that faction to goods contracts alone: a
## Raider may sell to Babylon 5, not take its other jobs.
static func _in_scope(o: Objective, faction: Faction, registry: FactionRegistry,
		carrier_id := 0, cover: Faction = null) -> bool:
	var side := registry.get_by_id(o.faction_id)
	if faction == null or side == null:
		return false
	if o.open_to_outsiders and not Hostility.at_war(cover if cover and o.is_contract() else faction, side):
		return true
	if carrier_id != 0 and o.type in AIR_GROUP_TYPES and o.params.get("anchor_ship_id", 0) == carrier_id \
			and not Hostility.at_war(faction, side):
		return true
	if o.is_led():  # Players of the whole side, sides above the base's too, may join (owner, 2026-12-30).
		return faction.top_faction == side.top_faction
	return faction == side or faction.is_a_parent(side)


## Whether [param o] is a patrol round another ship or station than [param carrier_id],
## a player's home (0: none, so every patrol is). Owner, 2026-12-27: players fly their
## home station's patrols only, not every one their side posts; NPCs aren't held to it. The same for
## leading a wing mission: its pilots are the base's.
static func _is_patrol_elsewhere(o: Objective, carrier_id: int) -> bool:
	return (o.type == Objective.Type.PATROL or o.type == Objective.Type.HYPERSPACE_PATROL and o.is_for_players() \
			or o.type == Objective.Type.WING_MISSION and not o.is_led()) \
			and (carrier_id == 0 or o.params.get("anchor_ship_id", 0) != carrier_id)


func _where(test: Callable) -> Array[Objective]:
	var out: Array[Objective] = []
	for o: Objective in _objectives.values():
		if test.call(o):
			out.append(o)
	return out
