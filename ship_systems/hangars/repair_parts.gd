class_name RepairParts
extends RefCounted
## Server: the Machined Parts that repairs use up (owner, 2026-12-25). Whoever does the
## repair takes them from its own hold: the station or capital ship whose hangar a
## ship is stored in (HangarUpkeep), or the station whose dock a capital ship is at
## (CapitalDocking). With none aboard, repairs wait. They restock by trading.
##
## A repair comes in small steps, each worth less than a whole unit. Nothing is
## kept between steps: damage is worth a whole number of parts, rounded up, and
## a step uses the difference between before and after. So a repair takes the
## same parts however long it lasts, across restarts too.

const GOOD := &"b5:machined_parts"
## Hull points a unit mends, on a ship whose systems are as badly hurt: a wrecked
## Starfury (200) takes 10, a wrecked Hyperion (1000) 50. A placeholder.
const HULL_PER_PART := 20.0
## Units a station or carrier wants, and starts a new world with, when its
## scenario says nothing about them. A placeholder.
const WANTED := 200


## How badly hurt a ship is, 0 (whole) to 1 (a wreck): half is its hull, half its
## systems, by their [param points] of [param maxima]. All hull if it has none.
static func damage(hull: int, full_hull: int, points: PackedFloat32Array, maxima: PackedFloat32Array) -> float:
	var hull_gone := 1.0 - float(hull) / maxf(full_hull, 1.0)
	if maxima.is_empty():
		return hull_gone
	var gone := 0.0
	for i in mini(points.size(), maxima.size()):
		gone += 1.0 - points[i] / maxf(maxima[i], 0.001)
	return 0.5 * hull_gone + 0.5 * gone / maxima.size()


## The units it takes to make whole a ship of [param full_hull] hurt by [param share].
static func units_for(full_hull: int, share: float) -> int:
	return maxi(0, ceili(full_hull * share / HULL_PER_PART - 0.0001))


## The units [param repairer] uses to bring a ship of [param full_hull] from
## [param before] to [param after] (damage), or -1 when it hasn't enough, or
## has none at all. Arenas use none (RespawnRules.unlimited_craft).
static func needed(repairer: SpaceObject, full_hull: int, before: float, after: float) -> int:
	if RespawnRules.unlimited_for(repairer):
		return 0
	var count := units_for(full_hull, before) - units_for(full_hull, after)
	var aboard := repairer.cargo.units(GOOD) if repairer else 0
	return count if aboard >= maxi(count, 1) else -1


## Takes [param count] units (needed) from [param repairer]'s hold.
static func use(repairer: SpaceObject, count: int) -> void:
	if count > 0:
		repairer.cargo.remove(GOOD, count)


## [param object] as a world is built: with somewhere to repair ships, it wants
## WANTED units and has them, unless its scenario said how many. One from a
## save keeps what it had, or gets WANTED if that save is from before parts (its
## scenario's own stock is for new worlds only: Market.open).
static func provision(object: SpaceObject) -> void:
	var ship := object as Ship
	if ship == null or not (ship.is_station or ship.is_capital) or not ship.cargo.exists() \
			or RespawnRules.unlimited_for(ship) \
			or (ShipStorage.all_of(ship).is_empty() and ship.find_children("*", "CapitalDock").is_empty()):
		return
	var scenario_says := ship.cargo.target(GOOD) > 0
	if not scenario_says:
		ship.cargo.set_target(GOOD, WANTED)
	if ship.cargo.was_saved(GOOD):
		return
	if ship.cargo.restored or not scenario_says:
		ship.cargo.add(GOOD, WANTED)
