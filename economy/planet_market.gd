class_name PlanetMarket
extends RefCounted
## A body's orbital trade station (economy slice 5, #33; owner, 2026-12-19):
## the only place players trade with a planet. Each economy tick its stock
## moves toward what the body's population implies (BodyEconomy):
## - a good the body exports (supply over demand) flows in, up to the market's
##   target: the planet sells it to the station, which pays out of the world
##   (Ledger.sink), as much as its operating fund covers;
## - a good it imports flows out while there is any: its people buy it, paying
##   new money into the fund (Ledger.mint). Planets are the money source.
## Each unit is priced as a trader's would be (Market.quote_sell / quote_buy).
## Goods the body neither needs nor makes are left to the scenario's market.
##
## Server only, run by the EconomyTick after the zone's Production (Market.planet).
## Flows are whole units: the part of a unit left over carries to the next
## tick, and isn't saved (under a unit per good is lost on a restart).

var body: BodyEconomy
var market: Market
var ledger: Ledger
## The station's operating fund.
var fund: Account
## Good ID -> the part of a unit of flow not yet moved (signed).
var _carry := {}


func _init(p_body: BodyEconomy, p_market: Market, p_ledger: Ledger, p_fund: Account) -> void:
	body = p_body
	market = p_market
	ledger = p_ledger
	fund = p_fund


## The goods the body moves: every good it needs or makes, and models.
func goods() -> Array[StringName]:
	var out: Array[StringName] = []
	var registry := market._registry()
	for id in registry.ids_in_order(&"good"):
		var good := registry.good(id)
		if good and body.models(id) and (body.demand_per_hour(good) > 0.0 or body.supply_per_hour(good) > 0.0):
			out.append(id)
	return out


## Sets the market's targets: for each good the body moves, the larger of the
## scenario's (already set) and the body's.
func open() -> void:
	var registry := market._registry()
	for id in goods():
		var hold := market.hold
		hold.set_target(id, maxi(hold.target(id), body.target(registry.good(id))))


## [param seconds] of game time pass: each good's stock moves by its net flow.
func run(seconds: float) -> void:
	var registry := market._registry()
	for id in goods():
		var flow: float = body.net_per_hour(registry.good(id)) * seconds / 3600.0 + _carry.get(id, 0.0)
		var whole := int(flow)  # Toward zero.
		_carry[id] = flow - whole
		var moved := _supply(id, whole) if whole > 0 else _demand(id, -whole)
		if moved < absi(whole):
			_carry[id] = 0.0  # Full, empty or broke: no backlog builds up.


## The planet sells up to [param count] of [param id] to the station, which
## stops at its target, its hold's room and what its fund pays. Returns how many.
func _supply(id: StringName, count: int) -> int:
	var n := mini(count, market.buys_up_to(id))
	if n > 0 and market.quote_sell(id, n) > fund.balance:
		var lo := 0  # Pays for lo; not for hi. Each unit costs at least 1.
		var hi := n
		while hi - lo > 1:
			var mid := (lo + hi) / 2
			if market.quote_sell(id, mid) <= fund.balance:
				lo = mid
			else:
				hi = mid
		n = lo
	if n <= 0:
		return 0
	var cost := market.quote_sell(id, n)  # Before the stock rises.
	var added := market.hold.add(id, n)
	if added < n:  # buys_up_to fits them; only float slack lands here.
		cost = market.quote_sell(id, added) if added > 0 else 0
		cost = mini(cost, fund.balance)
	if cost > 0 and not ledger.sink(fund, cost, "bought %d %s from %s" % [added, id, body.body_id]):
		market.hold.remove(id, added)
		return 0
	return added


## Its people buy up to [param count] of [param id] from the station's stock.
## Returns how many.
func _demand(id: StringName, count: int) -> int:
	var n := mini(count, market.stock(id))
	if n <= 0:
		return 0
	var income := market.quote_buy(id, n)
	market.hold.remove(id, n)
	if income > 0:
		ledger.mint(fund, income, "%s bought %d %s" % [body.body_id, n, id])
	return n
