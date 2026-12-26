class_name MarketMemory
extends RefCounted
## Server: what a side knows of a station's market (owner, 2026-12-23, as X4).
## Its own side's markets are known live, wherever they are; allies' too, once
## there is diplomacy (is_live). Any other's is known as it was when the side's
## sensors last saw the station (Faction.market_memory of its top faction).
##
## Looked at once a minute, on the economy tick, and whenever someone asks. Not
## saved, as contacts aren't: after a restart a station has to be seen again.


## What [param side] knows [param station] offers: Market.offers, live or
## remembered; empty when it never saw it.
static func of(side: Faction, station: Ship) -> Dictionary:
	if is_live(side, station):
		return (station.get_component(Market) as Market).offers()
	if _sees(side, station):
		_remember(side, station)
	return side.top_faction.market_memory.get(station.ship_id, {})


## Whether [param side] knows [param station]'s market as it is now.
static func is_live(side: Faction, station: Ship) -> bool:
	return station.faction != null and station.faction.top_faction == side.top_faction


## Server: each side takes note of the markets it sees in [param zone].
static func observe(galaxy: Galaxy, zone: Node) -> void:
	var system := zone as System
	if system == null:
		return
	for ship in system.get_ships():
		if not ship.is_station or ship.is_queued_for_deletion() or ship.get_component(Market) == null:
			continue
		for side in galaxy.factions.top_level():
			if not is_live(side, ship) and _sees(side, ship):
				_remember(side, ship)


static func _remember(side: Faction, station: Ship) -> void:
	side.top_faction.market_memory[station.ship_id] = (station.get_component(Market) as Market).offers()


static func _sees(side: Faction, station: Ship) -> bool:
	# Untyped: a freed ship in the list can't be passed to a typed argument, which ends any() with false.
	return side.owned_ships.any(func(s: Variant) -> bool:
			return is_instance_valid(s) and s is Ship and station in (s as Ship).detected_ships)
