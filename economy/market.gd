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

## What the station wants: good ID -> target stock. A good not here isn't traded.
@export var targets: Dictionary[StringName, int] = {}
## What its hold has when the station is made.
## Holds are not saved yet, so a restart fills it like this again.
@export var starting_stock: Dictionary[StringName, int] = {}

## Where goods are looked up. Null: its hold's (the game's Content by default).
var content: ContentRegistry

## The hold it trades from: its object's CargoHold.
var hold: CargoHold:
	get:
		if _hold == null and object:
			_hold = object.get_component(CargoHold) as CargoHold
		return _hold
var _hold: CargoHold
var _shown := {}  # Clients: the offers the server sent.
var _goods := {}  # Good ID -> Good, read once: offers are made every network frame.


func _ready() -> void:
	if hold == null or not _is_server():
		return
	for id in targets:
		hold.set_target(id, targets[id])
	for id in starting_stock:
		hold.add(id, starting_stock[id])


## Whether it trades [param good_id]: its hold has a target for it.
func trades(good_id: StringName) -> bool:
	return hold != null and hold.target(good_id) > 0


## The goods it trades, in ID order.
func goods() -> Array[StringName]:
	var out: Array[StringName] = []
	if hold == null:
		return out
	out.assign(hold.targets().keys())
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


## The price of the next unit of [param good_id] at its stock now.
func price(good_id: StringName) -> int:
	return _price_at(good_id, hold.units(good_id))


## How many units of [param good_id] it will sell: all it holds of a good it
## trades.
func sells_up_to(good_id: StringName) -> int:
	return hold.units(good_id) if trades(good_id) else 0


## How many units of [param good_id] it will buy: up to its target, and no
## more than fit in its hold.
func buys_up_to(good_id: StringName) -> int:
	if not trades(good_id):
		return 0
	return clampi(hold.target(good_id) - hold.units(good_id), 0, hold.units_that_fit(good_id))


## What [param count] units of [param good_id] cost to buy from it: each unit
## at the stock it leaves (so a big buy pays more as stock falls).
func quote_buy(good_id: StringName, count: int) -> int:
	var stock := hold.units(good_id)
	var total := 0
	for k in count:
		total += _price_at(good_id, stock - k)
	return total


## What it pays for [param count] units of [param good_id]: each unit at the
## stock it brings it to, so buying a unit and selling it back gains nothing.
func quote_sell(good_id: StringName, count: int) -> int:
	var stock := hold.units(good_id)
	var total := 0
	for k in count:
		total += _price_at(good_id, stock + k + 1)
	return total


## What it shows a trader, on every machine: good ID -> [price, stock, buys up
## to], for each good it trades.
func offers() -> Dictionary:
	if hold == null or not _is_server():
		return _shown
	var out := {}
	for id in goods():
		out[id] = [price(id), hold.units(id), buys_up_to(id)]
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


## Trades [param count] units of [param good_id] with the ship [param trader]
## flies, whole or not at all: they buy, or with [param selling] sell.
## [param quoted] is the total they were shown: a worse one is refused, since
## another trader may have moved the price. Their wallet pays or is paid, or
## with [param for_faction] their faction's treasury, by its spending rules.
## Returns why not ("" when done). Everything is checked before anything moves.
func trade(trader: Character, good_id: StringName, count: int, selling: bool, quoted: int,
		for_faction := false) -> String:
	if trader == null or open_to(trader) != self:
		return "not at the helm of a ship docked here"
	var ship := trader.current_ship
	if Hostility.hostile(ship.faction, object.faction):
		return "hostile ships don't trade here"
	var cargo := ship.get_component(CargoHold) as CargoHold
	if cargo == null:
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
	return ""


## The player at this ship's helm asks to trade (trade). Who asks comes from
## the connection.
@rpc("any_peer", "call_local", "reliable")
func request_trade(good_id: StringName, count: int, selling: bool, quoted: int, for_faction: bool) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	var trader := sender_character()
	var why := trade(trader, good_id, count, selling, quoted, for_faction)
	if trader:
		Log.log([trader.name, " ", "sells " if selling else "buys ", count, " ", good_id, " at ", object.name,
				": ", why if why else "done"], Log.MessageType.INFO)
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


func _is_server() -> bool:
	return not is_inside_tree() or not multiplayer.has_multiplayer_peer() or multiplayer.is_server()


func _price_at(good_id: StringName, stock: int) -> int:
	if not _goods.has(good_id):
		_goods[good_id] = _registry().good(good_id)
	var good: Good = _goods[good_id]
	return good.price_at(stock, hold.target(good_id)) if good else 0


func _registry() -> ContentRegistry:
	if content:
		return content
	if hold and hold.content:
		return hold.content
	return Content.registry
