class_name AssignedFighter
extends RefCounted
## Server: the fighter a player in a military faction (Faction.military) is assigned
## (#88; owner 2026-12-27: they get one on joining, and their ready room lists it alone).
## It stays the faction's, with ShipOwnership.assigned_pilot_id set, so AccessRules lets
## nobody else take it, and below Faction.any_craft_rank refuses its pilot the faction's other ships.
##
## No state: ensure is asked as they join, whenever their ready room's list is, and as they
## launch. So a new life (a new pilot ID), a lost fighter, a crash that lost the assignment and
## a save from before all come right the next time they look. Theirs docked with them at
## another base is there with them, and still theirs. Where it comes from, first to last:
##
## 1. One kept at this base past those its NPC pilots aboard need (or one whose player is
##    away or dead: whoever comes back is given another).
## 2. The same from another base of their side, sent over at once. It stays that base's,
##    which pays to replace it.
## 3. One an NPC pilot here would have flown: a player comes first, as in a recall.
##
## None of those: they are told why, and when the next one comes (HangarUpkeep). An arena
## (RespawnRules.unlimited_craft) and a carrier without a hangar launch new ones instead.


## Whether [param who] is assigned a fighter.
static func applies_to(who: Character) -> bool:
	return who != null and who.is_player() and who.faction != null and who.faction.military


## Server: sees to it that [param who], aboard [param base], has a fighter there. Why not,
## as they are told it, or "" (also for whoever isn't assigned one).
static func ensure(base: Ship, who: Character) -> String:
	if not applies_to(who) or base == null or base.galaxy == null or RespawnRules.unlimited_for(base) \
			or ShipStorage.all_of(base).is_empty() or _has_one(base, who):
		return ""
	if not _same_side(base, who.faction):
		return "Your fighter isn't here, and %s has none of your side's." % base.name
	var found := _free_at(base, true)
	if found.is_empty():
		found = _sent_from_elsewhere(base, who.faction)
	if found.is_empty():
		found = _free_at(base, false)
	if found.is_empty():
		return _why_none(base)
	_assign(base, who, found)
	return ""


## Whether [param base] has a fighter for one more of [param faction]'s players without
## taking an NPC pilot's: where a random start puts them, if any does.
static func has_spare(base: Ship, faction: Faction) -> bool:
	return _same_side(base, faction) and not _free_at(base, true).is_empty()


## Whether [param who]'s fighter is kept at [param base]. Not a shuttle assigned to them.
static func _has_one(base: Ship, who: Character) -> bool:
	for hangar in ShipStorage.all_of(base):
		for record in hangar.stored():
			if hangar.ownership_of(record).assigned_pilot_id == who.pilot_id \
					and not StoredHold.is_cargo_ship(record) and ShipLaunch.craft_refusal(hangar, record, who) == "":
				return true
	return false


## The best-kept fighter at [param base] to assign, {"hangar", "record"}, or {}: nobody's
## before one whose player is away, the newest of a hangar's (NPC pilots take the oldest).
## With [param spare_npcs], none its NPC pilots aboard need.
static func _free_at(base: Ship, spare_npcs: bool) -> Dictionary:
	var best := {}
	var best_condition := -1.0
	var away := {}
	var away_condition := -1.0
	var unassigned := 0
	for hangar in ShipStorage.all_of(base):
		var records := hangar.stored().duplicate()
		records.reverse()
		for record: ObjectRecord in records:
			var o := hangar.ownership_of(record)
			if record.content_id != base.launch_ship_id or not Content.registry.has(record.content_id) \
					or record.transponder != null or not _is_sides(base, o):
				continue
			var condition := ShipLaunch.condition_of(record)
			if o.assigned_pilot_id == 0:
				if o.home_id not in [0, base.ship_id]:
					continue  # A visitor's: its pilot is aboard, and flies it home.
				unassigned += 1
				if condition > best_condition:
					best = {"hangar": hangar, "record": record}
					best_condition = condition
			elif _is_away(base.galaxy, o.assigned_pilot_id) and condition > away_condition:
				away = {"hangar": hangar, "record": record}
				away_condition = condition
	if spare_npcs and unassigned <= CommanderReinforce.wing_aboard(base).size():
		return away
	return best if best else away


## A fighter another base of [param faction]'s side can spare, moved into [param base]'s
## hangar, as _free_at; {} when none can, or there is no room for it.
static func _sent_from_elsewhere(base: Ship, faction: Faction) -> Dictionary:
	var into: ShipStorage = null
	for hangar in ShipStorage.all_of(base):
		if into == null and hangar.takes_id(base.launch_ship_id) and not hangar.own_ships_only and hangar.has_room():
			into = hangar
	if into == null:
		return {}
	for system in base.galaxy.zones.systems():
		for other in system.get_ships():
			if other == base or other.is_queued_for_deletion() or not (other.is_station or other.is_capital) \
					or other.launch_ship_id != base.launch_ship_id or not _same_side(other, faction):
				continue
			var found := _free_at(other, true)
			if found.is_empty():
				continue
			var record: ObjectRecord = found.record
			record.ownership = (found.hangar as ShipStorage).ownership_of(record).copy()  # Before it moves: that base's.
			(found.hangar as ShipStorage).take(record)
			into.put(record)
			Log.log([other.name, " sends a ", record.content_id, " to ", base.name], Log.MessageType.INFO)
			return {"hangar": into, "record": record}
	return {}


## [param found] (_free_at) is [param who]'s now, and any other of the faction's fighters
## assigned to them, left elsewhere, is anyone's again.
static func _assign(base: Ship, who: Character, found: Dictionary) -> void:
	var record: ObjectRecord = found.record
	for system in base.galaxy.zones.systems():
		for ship in system.get_ships():
			for hangar in ShipStorage.all_of(ship):
				for other in hangar.stored():
					if other.ownership and not other.ownership.is_private() and other.content_id == record.content_id \
							and other.ownership.assigned_pilot_id == who.pilot_id:
						other.ownership.assigned_pilot_id = 0
						if _same_side(ship, who.faction):
							other.ownership.home_id = ship.ship_id  # Based where it was left, for the next one there.
	record.ownership = (found.hangar as ShipStorage).ownership_of(record).copy()
	record.ownership.assigned_pilot_id = who.pilot_id
	if record.object_id == 0:
		record.object_id = base.galaxy.ids.next_ship()  # Stocked, never flown.
	var title := "%s #%d" % [HangarCapability.type_name(record.content_id), record.object_id]
	Log.log([title, " assigned to ", who.name, " aboard ", base.name], Log.MessageType.INFO)
	ShipLaunch.tell(base, who, "%s: %s is assigned to you" % [
			who.rank_name() if who.rank_name() else String(who.name), title])


## Why [param base] has no fighter for a player, and when it will.
static func _why_none(base: Ship) -> String:
	var kind := HangarCapability.type_name(base.launch_ship_id)
	var text := "No %s is free for you aboard %s, and no other base can send one." % [kind, base.name]
	for hangar in ShipStorage.all_of(base):
		for next in hangar.replacements():
			if next.content_id != base.launch_ship_id:
				continue
			if not next.paid:
				return text + " A new one is ordered, and waits for %s to pay for it." % base.name
			return text + " A new one arrives in about %d min." % maxi(1,
					ceili((hangar.replacement_seconds - next.elapsed) / 60.0))
	return text + " You get the next one to come back."


## Whether pilot [param pilot_id] is a player who isn't playing, or is no more.
static func _is_away(galaxy: Galaxy, pilot_id: int) -> bool:
	var c := galaxy.zones.character_by_pilot_id(pilot_id)
	return c == null or (c.is_player() and not c.player_connected)


static func _same_side(base: Ship, faction: Faction) -> bool:
	return base.faction != null and faction != null and base.faction.top_faction == faction.top_faction


## Whether [param ownership] is of a ship of [param base]'s side, no person's nor a company's.
static func _is_sides(base: Ship, ownership: ShipOwnership) -> bool:
	if ownership.is_private():
		return false
	var owner := base.galaxy.factions.get_by_id(ownership.owner_faction_id)
	return owner != null and not owner.is_company() and _same_side(base, owner)
