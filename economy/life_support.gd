class_name LifeSupport
extends RefCounted
## Server: what crews eat and drink (economy slice 6b, #34; owner, 2026-12-22),
## run for each zone once a minute of game time on the economy tick (Galaxy
## connects run_zone to EconomyTick.zone_ticked).
##
## A capital ship or a station uses goods from its own hold only: its crews
## restock by trading. Small craft are exempt, as their carrier covers them. The
## crew is Crew.max_crew, the full complement, since few are characters in the
## game, until crews are managed. Civilians aboard use what a world's people do,
## unless the station's planet market already feeds them (BodyEconomy.with_people).
##
## Out of a good it needs, it is short of supplies: its production runs at
## SHORT_WORK_RATE, and those aboard are warned (Purse, SupplyLabel). Nobody
## dies yet, and a ship has no other penalty yet.
##
## Nothing here is stored or saved. Shortage is read from the hold; and as a
## freighter's crew of 20 uses a unit in 20 hours, whole units come due by the
## clock (_due) rather than by adding up parts of a unit, which each jump to
## another zone and each restart would lose.

## How fast production runs while its station is short (owner, 2026-12-22).
const SHORT_WORK_RATE := 0.5
## Hours of its need that a hold wants, and starts a new world with, of a good
## its scenario says nothing about. A placeholder.
const SUPPLY_HOURS := 24.0

## Game time at the end of the minute being run, in seconds: func() -> float.
## Galaxy gives it the economy tick's slot; tests set their own.
var clock: Callable


## Server: [param seconds] of game time passed in [param zone] (a System).
func run_zone(zone: Node, seconds: float) -> void:
	if not zone.has_method(&"get_objects"):
		return
	var now: float = clock.call()
	for object: SpaceObject in zone.get_objects():
		var needs := needs_of(object)
		for id in needs:
			_want(object, id, needs[id])  # A ship new from another zone or a save has no targets.
			object.cargo.remove(id, _due(needs[id], now - seconds, now))


## Server: [param object] as a new world starts it: it wants SUPPLY_HOURS of
## each good it needs that its scenario set no target for, and has that aboard
## unless a save says how much it had.
func provision(object: SpaceObject) -> void:
	var needs := needs_of(object)
	for id in needs:
		if _want(object, id, needs[id]) and not object.cargo.was_saved(id):
			object.cargo.add(id, object.cargo.target(id))


## What [param object] uses in an hour of game time: good ID -> units. Empty
## for small craft, objects with no crew or no hold, and in an arena, where
## supplies are unlimited (RespawnRules.unlimited_craft).
static func needs_of(object: SpaceObject) -> Dictionary[StringName, float]:
	var out: Dictionary[StringName, float] = {}
	var ship := object as Ship
	if ship == null or not (ship.is_capital or ship.is_station) or not ship.cargo.exists() \
			or RespawnRules.unlimited_for(ship):
		return out
	var crew := ship.get_node_or_null("Crew")
	var complement: int = crew.max_crew if crew else 0
	var market := ship.get_component(Market) as Market
	var body: BodyEconomy = market.planet.body if market and market.planet else null
	var civilians := 0 if body else ship.civilian_population
	for id in Content.registry.ids_in_order(&"good"):
		var good := Content.registry.good(id)
		if good == null or (body and not body.models(id)):
			continue  # Babylon 5 grows its own food, for its crew too.
		var need := complement * good.need_per_crew_hour + civilians * good.need_per_capita_hour
		if need > 0.0:
			out[id] = need
	return out


## The goods [param object] needs and has none of, in ID order; empty when it
## is not short of supplies. Server only: clients don't have its hold.
static func short_of(object: SpaceObject) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in needs_of(object):
		if object.cargo.units(id) == 0:
			out.append(id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


## How fast [param object]'s production runs: slower when it is short.
static func work_rate(object: SpaceObject) -> float:
	return 1.0 if short_of(object).is_empty() else SHORT_WORK_RATE


## Sets the stock of [param id] that [param object] wants, if nothing else has.
## True when it did.
static func _want(object: SpaceObject, id: StringName, per_hour: float) -> bool:
	if object.cargo.target(id) > 0:
		return false
	object.cargo.set_target(id, ceili(per_hour * SUPPLY_HOURS - 1.0e-9))
	return true


## Whole units due between two game times at [param per_hour]: each falls due
## at a fixed moment, so runs that follow on from each other miss none.
static func _due(per_hour: float, from_seconds: float, to_seconds: float) -> int:
	return maxi(0, floori(per_hour * to_seconds / 3600.0) - floori(per_hour * from_seconds / 3600.0))
