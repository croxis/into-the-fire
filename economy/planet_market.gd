class_name PlanetMarket
extends RefCounted
## A body's orbital trade station (economy slice 5, #33; owner, 2026-12-19):
## the only place players trade with a planet. The station stands for the colony:
## goods go up and down in shuttles nobody sees, and no money changes hands (owner,
## 2026-12-30). Once an hour of game time, for what the body's population implies
## (BodyEconomy):
## - a good the body exports (supply over demand) appears in the station's stock, up
##   to the market's target;
## - a good it imports goes from the stock, as much as there is.
## What didn't fit or wasn't there is not made up for later.
## Goods the body neither needs nor makes are left to the scenario's market.
##
## Server only, run by the EconomyTick after the zone's Production (Market.planet).
## Batches are whole units: the part of a unit left over carries to the next, and
## isn't saved (under a unit per good is lost on a restart).

## Hours of game time between batches. On the world's own hours
## (EconomyTick.hours_passed), so a save needs nothing for it.
const HOURS := 1.0

var body: BodyEconomy
var market: Market
## Good ID -> the part of a unit not yet moved (signed).
var _carry := {}


func _init(p_body: BodyEconomy, p_market: Market) -> void:
	body = p_body
	market = p_market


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


## HOURS have passed: what the body made and used in them comes and goes at once.
func run_batch() -> void:
	var registry := market._registry()
	for id in goods():
		var flow: float = body.net_per_hour(registry.good(id)) * HOURS + _carry.get(id, 0.0)
		var whole := int(flow)  # Toward zero.
		_carry[id] = flow - whole
		if whole > 0:
			market.hold.add(id, mini(whole, market.buys_up_to(id)))
		elif whole < 0:
			market.hold.remove(id, mini(-whole, market.stock(id)))
