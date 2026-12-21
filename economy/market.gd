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

## Where goods are looked up. Null: its hold's (the game's Content by default).
var content: ContentRegistry

## The hold it trades from: its object's CargoHold.
var hold: CargoHold:
	get:
		if _hold == null and object:
			_hold = object.get_component(CargoHold) as CargoHold
		return _hold
var _hold: CargoHold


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


## Clients: good ID -> [price, stock, buys up to], for each good it trades.
func get_state() -> Variant:
	if hold == null:
		return null
	var out := {}
	for id in goods():
		out[id] = [price(id), hold.units(id), buys_up_to(id)]
	return out


func _price_at(good_id: StringName, stock: int) -> int:
	var good := _registry().good(good_id)
	return good.price_at(stock, hold.target(good_id)) if good else 0


func _registry() -> ContentRegistry:
	if content:
		return content
	if hold and hold.content:
		return hold.content
	return Content.registry
