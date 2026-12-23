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

## Credits a ship with a cargo hold pays to dock here.
@export var docking_fee := 0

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


## The price of the next unit of [param good_id] at its stock now.
func price(good_id: StringName) -> int:
	return _price_at(good_id, stock(good_id))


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
		total += _price_at(good_id, held - k)
	return total


## What it pays for [param count] units of [param good_id]: each unit at the
## stock it brings it to, so buying a unit and selling it back gains nothing.
func quote_sell(good_id: StringName, count: int) -> int:
	var held := stock(good_id)
	var total := 0
	for k in count:
		total += _price_at(good_id, held + k + 1)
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
	if craft_id == 0:
		if trader == null or open_to(trader) != self:
			return "not at the helm of a ship docked here"
		var ship := trader.current_ship
		if Hostility.hostile(ship.faction_to(object.faction), object.faction):
			return "hostile ships don't trade here"
		return _trade_with(ship.cargo, trader, good_id, count, selling, quoted, for_faction)
	var found := StoredHold.find(object, trader, craft_id)
	if found.has("why"):
		return found.why
	if Hostility.hostile(trader.faction_to(object.faction), object.faction):
		return "hostile ships don't trade here"
	var record: ObjectRecord = found.record
	var cargo := StoredHold.hold_of(record)
	var why := _trade_with(cargo, trader, good_id, count, selling, quoted, for_faction)
	StoredHold.write_back(record, cargo)
	return why


func _trade_with(cargo: CargoHold, trader: Character, good_id: StringName, count: int, selling: bool,
		quoted: int, for_faction: bool) -> String:
	if not cargo.exists():
		return "no cargo hold"
	if count < 1:
		return "nothing to trade"
	if not trades(good_id):  # Before anything looks the good up: a client names it.
		return "not traded here"
	if for_faction and trader.faction == null:
		return "no faction to trade for"
	# Within these limits, so a quote never counts further than the stock.
	if selling:
		if count > cargo.units(good_id):
			return "not that many aboard"
		if count > buys_up_to(good_id):
			return "the station wants %d at most" % buys_up_to(good_id)
	else:
		if not _contracts(good_id).is_empty():
			return "the station is short of it and sells none"
		if count > sells_up_to(good_id):
			return "only %d in stock" % sells_up_to(good_id)
		if count > cargo.units_that_fit(good_id):
			return "room for only %d" % cargo.units_that_fit(good_id)
	var total := quote_sell(good_id, count) if selling else quote_buy(good_id, count)
	if (selling and total < quoted) or (not selling and total > quoted):
		return "the price has changed"
	var why := _pay(trader, total, selling, for_faction, "%s %d %s" % ["sold" if selling else "bought", count, good_id])
	if why:
		return why
	var from := cargo if selling else hold
	var to := hold if selling else cargo
	to.add(good_id, from.remove(good_id, count))
	if selling:
		_pay_contracts(trader, good_id, count, for_faction)
	return ""


## The goods contracts wanting what [param trader] just sold here pay whoever
## the sale did (ObjectiveBoard.deliver).
func _pay_contracts(trader: Character, good_id: StringName, count: int, for_faction: bool) -> void:
	var galaxy := object.galaxy
	var to := _economy().treasury(trader.faction) if for_faction else _economy().wallet_of(trader)
	var paid := galaxy.state.objectives.deliver(object.ship_id, good_id, count, trader.faction, galaxy.factions, to,
			trader.cover_faction())
	if paid > 0:
		Log.log([trader.name, " earned ", paid, " credits delivering ", good_id, " to ", object.name],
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
		return "" if economy.ledger.transfer(fund(), to, total, reason) else "the station can't pay %d" % total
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


func _price_at(good_id: StringName, at_stock: int) -> int:
	if not _goods.has(good_id):
		_goods[good_id] = _registry().good(good_id)
	var good: Good = _goods[good_id]
	return good.price_at(at_stock, target(good_id)) if good else 0


func _registry() -> ContentRegistry:
	if content:
		return content
	if hold and hold.content:
		return hold.content
	return Content.registry
