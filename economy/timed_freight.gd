class_name TimedFreight
extends RefCounted
## Server: goods moving between far stations of one system with no ship to see
## (#73; owner, 2026-12-24): the Sandbox's moons are hours from Io, further than
## NPC shuttles fly yet. A stand-in: a station leaves it (ScenarioShip.timed_freight)
## the day ships fly its routes.
##
## Once an hour of game time, for each good, the stations that take part buy it from
## the cheapest of them, neediest buyer first. So Io fills with what the moons make, and
## what players sell at Io goes on to the moons.
## - Whoever makes a good (its people or its recipe) sells it to all who want it, and buys
##   none. Not by price: Europa never fills its huge target, so its water looks dear.
## - Anyone else sells on only what is worth more to the buyer, or goods would go round in circles.
## - A load is at most MAX_UNITS and half of the seller's stock, and never takes the
##   buyer over its target, counting what is on the way.
## - It is paid for as it leaves, fund to fund, and arrives HOURS later.
## - Io keeps its last credits for traders (ScenarioShip.kept_credits).
##
## The loads are WorldState.freight, saved. Run for each zone once a minute on the
## economy tick (Galaxy connects run_zone to EconomyTick.zone_ticked).

## Hours of game time a load takes (owner, 2026-12-24).
const HOURS := 4.0
## The most units in one load.
const MAX_UNITS := 1000


## Goods on their way to a station.
class Load:
	extends RefCounted
	var to_id := 0  ## The station's ship ID.
	var good: StringName
	var units := 0
	var due_tick := 0


var _galaxy: Galaxy


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Server: [param seconds] of game time passed in [param zone] (a System).
func run_zone(zone: Node, seconds: float) -> void:
	var system := zone as System
	if system == null:
		return
	var stations: Array[Ship] = []
	for ship in system.get_ships():
		if ship.is_station and not ship.is_queued_for_deletion() and ship.get_component(Market) != null:
			stations.append(ship)
	_deliver(stations)
	if _galaxy.economy_tick.hours_passed(1.0, seconds):
		_send(stations.filter(func(s: Ship) -> bool: return _market(s).timed_freight))


## Units of [param good_id] on their way to [param station].
func coming(station: Ship, good_id: StringName) -> int:
	var out := 0
	for l in _galaxy.state.freight:
		if l.to_id == station.ship_id and l.good == good_id:
			out += l.units
	return out


## The loads that are due go into their stations' holds. One for a station that is
## gone stays on the list: harmless, and it can't be told from one in another zone.
func _deliver(stations: Array[Ship]) -> void:
	var by_id := {}
	for s in stations:
		by_id[s.ship_id] = s
	var left: Array[Load] = []
	for l in _galaxy.state.freight:
		var to: Ship = by_id.get(l.to_id)
		if to == null or l.due_tick > _galaxy.economy_tick.slot_tick:
			left.append(l)
			continue
		if not Content.registry.has(l.good):  # Its mod is gone: kept for when it is back.
			left.append(l)
			continue
		var added := to.cargo.add(l.good, l.units)
		l.units -= added
		if l.units > 0:  # No room: the rest waits.
			left.append(l)
		if added > 0:
			Log.log(["Freight: ", added, " ", l.good, " arrive at ", to.name], Log.MessageType.INFO)
	_galaxy.state.freight = left


func _send(stations: Array[Ship]) -> void:
	for good_id in Content.registry.ids_in_order(&"good"):
		var good := Content.registry.good(good_id)
		var buyers := stations.filter(func(s: Ship) -> bool: return _market(s).trades(good_id))
		var price := {}  # As they will be once what is on the way is there.
		for s: Ship in buyers:
			price[s] = good.price_at(s.cargo.units(good_id) + coming(s, good_id), s.cargo.target(good_id))
		var sellers := buyers.duplicate()
		# Ties by ID, so a world goes on the same after a reload.
		buyers.sort_custom(func(a: Ship, b: Ship) -> bool:
				return price[a] > price[b] if price[a] != price[b] else a.ship_id < b.ship_id)
		sellers.sort_custom(func(a: Ship, b: Ship) -> bool:
				return price[a] < price[b] if price[a] != price[b] else a.ship_id < b.ship_id)
		for buyer: Ship in buyers:
			if _makes(buyer, good_id, good):
				continue
			for seller: Ship in sellers:
				if seller != buyer:
					_ship(seller, buyer, good_id, good)


## Sends one load of what [param seller] can spare and [param buyer] wants, if any.
func _ship(seller: Ship, buyer: Ship, good_id: StringName, good: Good) -> void:
	var from := _market(seller)
	var to := _market(buyer)
	var held := buyer.cargo.units(good_id) + coming(buyer, good_id)
	var target := to.target(good_id)
	var budget := to.fund().balance - to.kept_credits
	var makes := _makes(seller, good_id, good)
	var lo := 0
	var hi := mini(MAX_UNITS, mini(from.sells_up_to(good_id) / 2, target - held))
	while lo < hi:  # The last unit still worth moving, and paid for: both only get worse.
		var mid := (lo + hi + 1) / 2
		if (makes or good.price_at(held + mid, target) > good.price_at(from.stock(good_id) - mid + 1, from.target(good_id))) \
				and from.quote_buy(good_id, mid) <= budget:
			lo = mid
		else:
			hi = mid - 1
	if lo == 0 or not _galaxy.state.economy.ledger.transfer(to.fund(), from.fund(), from.quote_buy(good_id, lo),
			"freight: %d %s" % [lo, good_id]):
		return
	var l := Load.new()
	l.to_id = buyer.ship_id
	l.good = good_id
	l.units = seller.cargo.remove(good_id, lo)
	l.due_tick = _galaxy.economy_tick.slot_tick + roundi(HOURS * 3600.0 * NetworkTime.tickrate)
	_galaxy.state.freight.append(l)
	Log.log(["Freight: ", l.units, " ", good_id, " leave ", seller.name, " for ", buyer.name], Log.MessageType.INFO)


## Whether [param station]'s people export [param good_id], or its recipes make it.
static func _makes(station: Ship, good_id: StringName, good: Good) -> bool:
	var planet := _market(station).planet
	if planet and planet.body.models(good_id) and planet.body.net_per_hour(good) > 0.0:
		return true
	for p: Production in station.get_components(Production):
		if p.recipe and p.recipe.outputs.has(good_id):
			return true
	return false


static func _market(station: Ship) -> Market:
	return station.get_component(Market) as Market
