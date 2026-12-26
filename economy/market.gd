class_name Market
extends SpaceObjectComponent
## A station's market (economy slice 3, #31): it trades the goods its CargoHold
## has a target stock for, priced X4 style by stock against that target
## (Good.price_at). It sells all it holds of a traded good, and buys until it
## reaches the target or its hold is full.
##
## Its prices and stock are its state for clients (get_state): the object's
## synchronizer sends them only when they change, and only to clients that
## know the station (fog of war). Trades are the server's (Market.trade).

## The server answered this player's trade: why not, or "" when it was done.
signal trade_answered(why: String)

const OWN_SIDE_ONLY := "it trades with its own side only"

## Credits a ship with a cargo hold pays to dock here.
@export var docking_fee := 0
## Above 0: it pays this share of a good's base price, however much it holds, and
## asks markup more for one (the Raider carrier, #77; owner, 2026-12-25: half).
## Kept at or below every good's min_price / base_price, or goods bought at a
## station would sell here at a gain. 0: by its stock, as a station.
@export var pays_share := 0.0
@export var markup := 0.1
## Trades with members of its object's own side only, whoever may dock.
@export var own_side_only := false

## Where goods are looked up. Null: its hold's (the game's Content by default).
var content: ContentRegistry

## The hold it trades from: its object's CargoHold.
var hold: CargoHold:
	get:
		if _hold == null and object:
			_hold = object.cargo
		return _hold
	set(value):
		_hold = value
## Server: the planet whose orbital trade station this is (economy slice 5),
## moving its stock each economy tick; null for none. Set by the WorldBuilder.
var planet: PlanetMarket
## Server, from the scenario on every boot (ScenarioShip), like its targets: it takes
## part in TimedFreight, keeps this much of its fund out of freight, and is given
## grant_credits by the faction named grant_from (StationGrants).
var timed_freight := false
var kept_credits := 0
var grant_from := ""
var grant_credits := 0
var _hold: CargoHold
var _shown := {}  # Clients: the offers the server sent.
var _goods := {}  # Good ID -> Good, read once: offers are made every network frame.


## Server: sets what it wants, [param targets], and fills its hold with [param stock]
## (ScenarioShip). A hold that came back from a save (CargoHold.restored) keeps
## the stock it had then.
func open(targets: Dictionary[StringName, int], stock: Dictionary[StringName, int]) -> void:
	for id in targets:
		hold.set_target(id, targets[id])
	if hold.restored:
		return
	for id in stock:
		hold.add(id, stock[id])


# What it offers (every machine: clients from what the server sent) -------------

## Whether it trades [param good_id]: it has a target for it.
func trades(good_id: StringName) -> bool:
	return target(good_id) > 0


## The goods it trades, in ID order.
func goods() -> Array[StringName]:
	var out: Array[StringName] = []
	if _deals():
		out.assign(hold.targets().keys())
	else:
		out.assign(_shown.keys())
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


## Units of [param good_id] it holds.
func stock(good_id: StringName) -> int:
	return hold.units(good_id) if _deals() else _offer(good_id, 1)


## Units of [param good_id] it wants to hold.
func target(good_id: StringName) -> int:
	return hold.target(good_id) if _deals() else _offer(good_id, 3)


## What the next unit of [param good_id] costs to buy at its stock now.
func price(good_id: StringName) -> int:
	return _asks_at(good_id, stock(good_id))


## How many units of [param good_id] it will sell: all it holds of a good it
## trades, but none of one it has a goods contract out for (ObjectiveBoard):
## it is short of it, and a load sold, bought back and sold again would earn
## the contract's reward each time.
func sells_up_to(good_id: StringName) -> int:
	if not _deals():
		return _offer(good_id, 4)
	return stock(good_id) if trades(good_id) and _contracts(good_id).is_empty() else 0


## How many units of [param good_id] it will buy: up to its target, or all a
## goods contract still wants if that is more (else what its people or recipes
## brought meanwhile would leave the contract unfillable), and no more than fit
## in its hold.
func buys_up_to(good_id: StringName) -> int:
	if not _deals():
		return _offer(good_id, 2)
	if not trades(good_id):
		return 0
	var wants := target(good_id) - stock(good_id)
	for o in _contracts(good_id):
		wants = maxi(wants, o.units_left())
	return clampi(wants, 0, hold.units_that_fit(good_id))


## What [param count] units of [param good_id] cost to buy from it: each unit
## at the stock it leaves (so a big buy pays more as stock falls).
func quote_buy(good_id: StringName, count: int) -> int:
	var held := stock(good_id)
	var total := 0
	for k in count:
		total += _asks_at(good_id, held - k)
	return total


## What it pays for [param count] units of [param good_id]: each unit at the
## stock it brings it to, so buying a unit and selling it back gains nothing.
func quote_sell(good_id: StringName, count: int) -> int:
	var held := stock(good_id)
	var total := 0
	for k in count:
		total += _pays_at(good_id, held + k + 1)
	return total


## What it shows a trader: good ID -> [price, stock, buys up to, target, sells
## up to], for each good it trades.
func offers() -> Dictionary:
	if not _deals():
		return _shown
	var out := {}
	for id in goods():
		out[id] = [price(id), stock(id), buys_up_to(id), target(id), sells_up_to(id)]
	return out


func get_state() -> Variant:
	return offers()


func apply_state(state: Variant) -> void:
	if state is Dictionary:
		_shown = state


# Trading (server) -------------------------------------------------------------

## The station's day-to-day money: what traders pay goes in, what it buys comes
## out, docking fees go in.
func fund() -> Account:
	return _economy().ledger.account(Account.Owner.STATION, object.ship_id, Account.FUND_OPERATING)


## The market [param character] can trade at now: that of the station the ship
## they fly is docked at; null for none. Clients ask it too, for the screen.
static func open_to(character: Character) -> Market:
	var ship := DockingPolicy.piloted_by(character)
	if ship == null or not ship.is_docked() or ship.docking.is_leaving():
		return null
	var station := ship.docking.station()
	return station.get_component(Market) as Market if station else null


## The market of the station (or carrier) [param character] is aboard, where
## they trade with ships kept in its hangars (#49); null for none. Clients ask
## it too, for the screen.
static func aboard(character: Character) -> Market:
	var at := character.current_ship if character else null
	return at.get_component(Market) as Market if at else null


## Takes the docking fee from the wallet of [param ship]'s pilot, as it docks.
## Only a ship with a cargo hold pays (a warship's is for its supplies). One
## who can't pay it all pays what they have, so they can still dock to sell their cargo.
func charge_docking(ship: Ship) -> void:
	if docking_fee <= 0 or not ship.cargo.exists():
		return
	for c in ship.get_crew():
		if DockingPolicy.piloted_by(c) != ship:
			continue
		var wallet := _economy().wallet_of(c)
		var fee := mini(docking_fee, wallet.balance)
		if _economy().ledger.transfer(wallet, fund(), fee, "docking fee"):
			ship.tell_players(&"_receive_comms_reply", "%s: docking fee, %d credits" % [object.name, fee])
		return


## Trades [param count] units of [param good_id] with the ship [param trader]
## flies, whole or not at all: they buy, or with [param selling] sell.
## [param quoted] is the total they were shown: a worse one is refused, since
## another trader may have moved the price. Their wallet pays or is paid, or
## with [param for_faction] their faction's treasury, by its spending rules.
## With [param craft_id], the hold is instead that of the ship of that ID kept
## in this station's hangars, for a trader aboard the station who may use it
## (hangars slice 6, #49: StoredHold). Returns why not ("" when done).
## Everything is checked before anything moves.
func trade(trader: Character, good_id: StringName, count: int, selling: bool, quoted: int,
		for_faction := false, craft_id := 0) -> String:
	if object.is_queued_for_deletion():
		return "%s is gone" % object.name
	if craft_id == 0:
		if trader == null or open_to(trader) != self:
			return "not at the helm of a ship docked here"
		if not _trades_with(trader.faction):
			return OWN_SIDE_ONLY
		var ship := trader.current_ship
		if Hostility.hostile(ship.faction_to(object.faction), object.faction):
			return "hostile ships don't trade here"
		return _trade_with(ship.cargo, trader, good_id, count, selling, quoted, for_faction)
	var found := StoredHold.find(object, trader, craft_id)
	if found.has("why"):
		return found.why
	if not _trades_with(trader.faction):
		return OWN_SIDE_ONLY
	if Hostility.hostile(trader.faction_to(object.faction), object.faction):
		return "hostile ships don't trade here"
	var record: ObjectRecord = found.record
	var cargo := StoredHold.hold_of(record)
	var why := _trade_with(cargo, trader, good_id, count, selling, quoted, for_faction)
	StoredHold.write_back(record, cargo)
	return why


func _trade_with(cargo: CargoHold, trader: Character, good_id: StringName, count: int, selling: bool,
		quoted: int, for_faction: bool) -> String:
	if for_faction and trader.faction == null:
		return "no faction to trade for"
	var refused := _refusal(cargo, good_id, count, selling)
	if refused:
		return refused
	var total := quote_sell(good_id, count) if selling else quote_buy(good_id, count)
	if (selling and total < quoted) or (not selling and total > quoted):
		return "the price has changed"
	var why := _pay(trader, total, selling, for_faction, _reason(good_id, count, selling))
	if why:
		return why
	_swap(cargo, good_id, count, selling)
	if selling:
		var to := _economy().treasury(trader.faction) if for_faction else _economy().wallet_of(trader)
		_pay_contracts(to, trader.faction, trader.cover_faction(), String(trader.name), good_id, count)
	return ""


## Why [param cargo] can't trade [param count] units of [param good_id] here,
## whoever pays, or "".
func _refusal(cargo: CargoHold, good_id: StringName, count: int, selling: bool) -> String:
	if not cargo.exists():
		return "no cargo hold"
	if count < 1:
		return "nothing to trade"
	if not trades(good_id):  # Before anything looks the good up: a client names it.
		return "not traded here"
	# Within these limits, so a quote never counts further than the stock.
	if selling:
		if count > cargo.units(good_id):
			return "not that many aboard"
		if count > buys_up_to(good_id):
			return "%s wants %d at most" % [object.name, buys_up_to(good_id)]
	else:
		if not _contracts(good_id).is_empty():
			return "%s is short of it and sells none" % object.name
		if count > sells_up_to(good_id):
			return "only %d in stock" % sells_up_to(good_id)
		if count > cargo.units_that_fit(good_id):
			return "room for only %d" % cargo.units_that_fit(good_id)
	return ""


## Whether it trades with members of [param side], by who they really are: a
## cover fools the hostility check alone.
func _trades_with(side: Faction) -> bool:
	return not own_side_only or (side != null and object.faction != null
			and side.top_faction == object.faction.top_faction)


## Whether [param character], aboard, would be served here (StoredHold.rows_for).
func serves(character: Character) -> bool:
	return _trades_with(character.faction) \
			and not Hostility.hostile(character.faction_to(object.faction), object.faction)


## Moves goods between this market's hold and [param cargo]; checked before.
func _swap(cargo: CargoHold, good_id: StringName, count: int, selling: bool) -> void:
	var from := cargo if selling else hold
	var to := hold if selling else cargo
	to.add(good_id, from.remove(good_id, count))


static func _reason(good_id: StringName, count: int, selling: bool) -> String:
	return "%s %d %s" % ["sold" if selling else "bought", count, good_id]


# A station trading for itself (server; CargoRun, #63) --------------------------

## Trades [param count] units of [param good_id] with the hold of
## [param record], station [param owner]'s own ship kept in a hangar here, whole
## or not at all. [param owner]'s operating fund pays or is paid, never its
## pilot's wallet. No quote to compare: whoever asks counts (count_to_buy,
## count_to_sell) and trades within one call, so no price moves in between.
## Returns why not ("" when done). At its own station: move_own.
func trade_for(owner: Ship, record: ObjectRecord, good_id: StringName, count: int, selling: bool) -> String:
	if owner == null or owner == object:
		return "not another station's"
	var theirs := _economy().ledger.account(Account.Owner.STATION, owner.ship_id, Account.FUND_OPERATING)
	return trade_from(theirs, owner.faction, String(owner.name), record, good_id, count, selling)


## trade_for with the account [param theirs] of whoever on [param side] owns the ship, called
## [param trader]: a trading company's treasury (CompanyTrade), which buys and sells everywhere.
func trade_from(theirs: Account, side: Faction, trader: String, record: ObjectRecord, good_id: StringName,
		count: int, selling: bool) -> String:
	if not _trades_with(side):
		return OWN_SIDE_ONLY
	if Hostility.hostile(side, object.faction):
		return "hostile ships don't trade here"
	var ledger := _economy().ledger
	var cargo := StoredHold.hold_of(record)
	var why := _refusal(cargo, good_id, count, selling)
	if why == "":
		var total := quote_sell(good_id, count) if selling else quote_buy(good_id, count)
		var payer := fund() if selling else theirs
		var payee := theirs if selling else fund()
		if ledger.transfer(payer, payee, total, _reason(good_id, count, selling)):
			_swap(cargo, good_id, count, selling)
			if selling:
				_pay_contracts(theirs, side, null, trader, good_id, count)
		else:
			why = "%s can't pay %d" % [object.name if selling else trader, total]
	StoredHold.write_back(record, cargo)
	return why


## Moves up to [param count] units of [param good_id] between this station's
## hold and that of [param record], its own ship kept here ([param unloading]:
## out of the ship). Both are the station's, so nothing is paid, and unloading
## stops at its hold's room, not its target. [param fetched]: they were bought
## elsewhere, so they count for the goods contracts out here, which pay its
## fund. Returns the units moved.
func move_own(record: ObjectRecord, good_id: StringName, count: int, unloading: bool, fetched := false) -> int:
	var cargo := StoredHold.hold_of(record)
	var most := mini(cargo.units(good_id), hold.units_that_fit(good_id)) if unloading \
			else mini(sells_up_to(good_id), cargo.units_that_fit(good_id))
	var moved := clampi(count, 0, most)
	if moved > 0:
		_swap(cargo, good_id, moved, unloading)
		if unloading and fetched:
			_pay_contracts(fund(), object.faction, null, String(object.name), good_id, moved)
	StoredHold.write_back(record, cargo)
	return moved


## How many units of [param good_id], [param most] at most, a buyer with
## [param budget] credits and the hold of [param record] can buy here, no unit
## for more than [param unit_limit] (0: any price; each costs more as stock falls).
func count_to_buy(record: ObjectRecord, good_id: StringName, most: int, unit_limit: int, budget: int) -> int:
	var cargo := StoredHold.hold_of(record)
	most = mini(most, mini(sells_up_to(good_id), cargo.units_that_fit(good_id)))
	cargo.free()
	var held := stock(good_id)
	var total := 0
	for k in maxi(most, 0):
		var each := _asks_at(good_id, held - k)
		total += each
		if total > budget or (unit_limit > 0 and each > unit_limit):
			return k
	return maxi(most, 0)


## How many units of [param good_id] from the hold of [param record] this
## station buys and can pay for, no unit for less than [param unit_floor]
## (0: any price; each fetches less as stock rises).
func count_to_sell(record: ObjectRecord, good_id: StringName, unit_floor: int) -> int:
	var aboard_units: int = record.cargo.units.get(good_id, 0) if record.cargo else 0
	var most := mini(aboard_units, buys_up_to(good_id))
	var held := stock(good_id)
	var budget := fund().balance
	var total := 0
	for k in maxi(most, 0):
		var each := _pays_at(good_id, held + k + 1)
		total += each
		if total > budget or each < unit_floor:
			return k
	return maxi(most, 0)


## The goods contracts wanting what [param seller] just sold here pay
## [param to], whoever the sale paid (ObjectiveBoard.deliver).
func _pay_contracts(to: Account, side: Faction, cover: Faction, seller: String, good_id: StringName,
		count: int) -> void:
	var galaxy := object.galaxy
	var paid := galaxy.state.objectives.deliver(object.ship_id, good_id, count, side, galaxy.factions, to, cover)
	if paid > 0:
		Log.log([seller, " earned ", paid, " credits delivering ", good_id, " to ", object.name],
				Log.MessageType.INFO)


## Server: the goods contracts out for [param good_id] here.
func _contracts(good_id: StringName) -> Array[Objective]:
	if object == null or object.galaxy == null:
		return []
	return object.galaxy.state.objectives.contracts_for(object.ship_id, good_id)


## A player asks to trade (trade): at the helm of a ship docked here, or with
## [param craft_id] aboard the station, with a ship kept in its hangars. Who
## asks comes from the connection; craft_id is only a choice, checked by trade.
@rpc("any_peer", "call_local", "reliable")
func request_trade(good_id: StringName, count: int, selling: bool, quoted: int, for_faction: bool,
		craft_id: int) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	var trader := sender_character()
	var why := trade(trader, good_id, count, selling, quoted, for_faction, craft_id)
	if trader and why == "":  # A refused good_id is whatever a client sent: kept out of the log.
		Log.log([trader.name, " sold " if selling else " bought ", count, " ", good_id, " at ", object.name,
				(" with ship %d" % craft_id) if craft_id else ""], Log.MessageType.INFO)
	elif trader:
		Log.log([trader.name, "'s trade at ", object.name, " refused: ", why], Log.MessageType.INFO)
	if sender == 0 or sender == multiplayer.get_unique_id():
		trade_answered.emit(why)
	elif sender in watchers():
		_answer_trade.rpc_id(sender, why)


@rpc("authority", "call_remote", "reliable")
func _answer_trade(why: String) -> void:
	trade_answered.emit(why)


func _pay(trader: Character, total: int, selling: bool, for_faction: bool, reason: String) -> String:
	var economy := _economy()
	if selling:
		var to := economy.treasury(trader.faction) if for_faction else economy.wallet_of(trader)
		return "" if economy.ledger.transfer(fund(), to, total, reason) \
				else _cannot_pay(total)
	if not for_faction:
		return "" if economy.ledger.transfer(economy.wallet_of(trader), fund(), total, reason) \
				else "you can't pay %d" % total
	# Asked first: spend would leave a request over the approval limit waiting,
	# and approved later it would pay for cargo that was never loaded.
	if economy.may_spend(trader, total) == Economy.Spend.NEEDS_APPROVAL:
		return "over what you may spend without your leader's approval"
	match economy.spend(trader, fund(), total, reason):
		Economy.Spend.SPENT:
			return ""
		Economy.Spend.REFUSED_ALLOWANCE:
			return "over your allowance"
		Economy.Spend.REFUSED_FUNDS:
			return "%s can't pay %d" % [trader.faction.resource_name, total]
	return "you may not spend %s's money" % trader.faction.resource_name


## How much it has left is for its own side to know.
func _cannot_pay(total: int) -> String:
	var why := "%s can't pay %d" % [object.name, total]
	return "%s: it has %d" % [why, fund().balance] if own_side_only else why


func _economy() -> Economy:
	return object.galaxy.state.economy


## Whether this machine works from the real hold: the server, not a client.
func _deals() -> bool:
	return hold != null and hold.exists() and _is_server()


## Client: field [param at] of what the server sent for [param good_id], or 0.
func _offer(good_id: StringName, at: int) -> int:
	return _shown[good_id][at] if _shown.has(good_id) else 0


func _is_server() -> bool:
	return not is_inside_tree() or not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


## What it asks for a unit of [param good_id] while it holds [param at_stock]:
## always more than it pays for one, or a trader could go round in circles.
func _asks_at(good_id: StringName, at_stock: int) -> int:
	if pays_share <= 0.0:
		return _price_at(good_id, at_stock)
	var pays := _pays_at(good_id, at_stock)
	return maxi(ceili(pays * (1.0 + markup) - 0.0001), pays + 1)


## What it pays for the unit of [param good_id] that brings it to [param at_stock].
func _pays_at(good_id: StringName, at_stock: int) -> int:
	if pays_share <= 0.0:
		return _price_at(good_id, at_stock)
	var good := _good(good_id)
	return maxi(roundi(good.base_price * pays_share), 1) if good else 0


## The price by stock (Good.price_at).
func _price_at(good_id: StringName, at_stock: int) -> int:
	var good := _good(good_id)
	return good.price_at(at_stock, target(good_id)) if good else 0


func _good(good_id: StringName) -> Good:
	if not _goods.has(good_id):
		_goods[good_id] = _registry().good(good_id)
	return _goods[good_id]


func _registry() -> ContentRegistry:
	if content:
		return content
	if hold and hold.content:
		return hold.content
	return Content.registry
