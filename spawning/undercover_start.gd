class_name UndercoverStart
extends RefCounted
## Starting under cover (owner, 2026-12-22): players of a faction the scenario
## lists (Scenario.undercover_starts: the Raiders) may spawn at any other side's
## station with a market, even when their own carrier is there. They pass for
## that station's faction, and a ship of the listed type waits in its hangar
## with a transponder hacked the same way (Transponder).
##
## The ship is lent: it stays their faction's (nobody buys or sells it),
## assigned to that pilot. A new life is a new pilot ID, so its record also lets
## the player in (ShipOwnership.allowed_players), which is how their old one is
## found and moved to where they start again: one each, never a pile of them.
##
## Server only; no state. SpawnService asks.


## What [param faction]'s players are lent, or &"" when they don't start under cover.
static func craft_for(galaxy: Galaxy, faction: Faction) -> StringName:
	return galaxy.spawns.undercover_starts.get(faction.resource_name, &"") if faction else &""


## The stations in [param system] where [param faction]'s players may start
## under cover now.
static func stations_in(system: System, faction: Faction, craft: StringName) -> Array:
	var names := []
	for ship in system.get_ships():
		if ship.is_station and not ship.is_queued_for_deletion() and not own_side(ship, faction) \
				and ship.faction != null and ship.get_component(Market) != null and ship.has_launch_bays() \
				and ship.has_crew_room() and hangar_for(ship, craft) != null:
			names.append(String(ship.name))
	return names


static func own_side(ship: Ship, faction: Faction) -> bool:
	return ship.faction != null and faction != null and ship.faction.top_faction == faction.top_faction


## The hangar of [param station] with room for a visitor's [param craft], or null.
static func hangar_for(station: Ship, craft: StringName) -> ShipStorage:
	for hangar in ShipStorage.all_of(station):
		if hangar.takes_id(craft) and not hangar.own_ships_only and hangar.has_room():
			return hangar
	return null


## Puts the ship lent to pilot [param pilot_id] of player [param player_id] in
## [param station]'s hangar: the one they had, wherever it is kept, else a new one.
static func lend(station: Ship, faction: Faction, pilot_id: int, player_id: int) -> void:
	var galaxy := station.galaxy
	var craft := craft_for(galaxy, faction)
	var hangar := hangar_for(station, craft)
	if hangar == null:
		return  # Before the old one is taken: it stays where it is.
	var record := _take_back(galaxy, faction, craft, player_id)
	if record == null:
		record = ObjectRecord.new()
		record.kind = &"ship"
		record.content_id = craft
		record.object_id = galaxy.ids.next_ship()
	record.health = null  # Whole: nobody repairs it at another side's station.
	record.faction_id = faction.faction_id
	record.ownership = ShipOwnership.for_faction(faction.faction_id)
	record.ownership.assigned_pilot_id = pilot_id
	record.ownership.allowed_players.append(player_id)
	record.transponder = ObjectRecord.Cover.new()
	record.transponder.faction_id = station.faction_id
	hangar.put(record)


## Lends [param who], back in the world (SpawnService.resume), a ship if they
## are under cover aboard a station with none they may take: the journal keeps
## the pilot through a crash, but not a ship lent since the last save.
static func lend_if_stranded(who: Character) -> void:
	var station := who.current_ship
	if station == null or not station.is_station or station.galaxy == null or who.faction == null \
			or who.cover_faction_id == Transponder.NOBODY or own_side(station, who.faction) \
			or craft_for(station.galaxy, who.faction) == &"" \
			or not ShipLaunch.pick_craft(station, who).has("why"):
		return
	lend(station, who.faction, who.pilot_id, who.get_player_id())


## Takes the ship lent to [param player_id] before out of the hangar it is in, or null.
static func _take_back(galaxy: Galaxy, faction: Faction, craft: StringName, player_id: int) -> ObjectRecord:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			for hangar in ShipStorage.all_of(ship):
				for r in hangar.stored():
					if r.content_id == craft and r.ownership and not r.ownership.is_private() \
							and r.ownership.owner_faction_id == faction.faction_id \
							and r.ownership.assigned_pilot_id != 0 and player_id in r.ownership.allowed_players:
						hangar.take(r)
						return r
	return null
