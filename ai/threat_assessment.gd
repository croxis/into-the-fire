class_name ThreatAssessment
extends RefCounted
## How threatened a ship (a station, a capital ship) is: what its commander
## sizes its patrol by (CommanderPatrol.wanted_fighters, through doctrine).
##
## Server. observe() runs once a second from the commander: every ship its side
## detects now (the top faction's ships share one sensor picture) that is
## one the commander's own faction attacks where it is, is remembered on that faction
## (Faction.contact_memory) with where it was seen: beside the body there
## (System.body_at), as the rest of that place moves on. Each faction keeps its own
## memory because hostility is its own: scores can differ within a side.
## Hostility here is by faction (Hostility.attacks), not by pilot: the
## commander is staff of a carrier or station, never in a wing, so an arena's
## rival wings (Hostility.hostile_to) are no threat to it.
## threat_to() sums those memories, each weighted down as it ages, until
## MEMORY_SECONDS have passed. Weighting by class and distance is a later step.

## How long a contact stays in memory after it was last seen.
const MEMORY_SECONDS := 60.0


## The time memories are kept by, seconds: the world's, so they don't age while
## it is paused (EmptyPause).
static func now() -> float:
	return NetworkTime.tick * NetworkTime.ticktime


## Remembers the hostile ships [param commander_ship]'s side sees at [param now]
## (seconds), and forgets those past MEMORY_SECONDS, no longer in the world or no longer its enemies.
static func observe(commander_ship: Ship, now: float) -> void:
	var side := commander_ship.faction
	if side == null:
		return
	# Untyped loops: a freed ship can still be listed in both (owned_ships until
	# its faction lets go, detected_ships until the next sensor scan).
	var looked_at := {}  # Once each: in a battle every ship of the side sees the same hostiles.
	for owned in side.top_faction.owned_ships:
		if not is_instance_valid(owned) or not owned is Ship:  # Only ships have sensors.
			continue
		for seen in owned.detected_ships:
			if not is_instance_valid(seen) or looked_at.has(seen):
				continue
			looked_at[seen] = true
			if seen.is_queued_for_deletion() or seen.faction == null \
					or not seen is Ship:  # A jump point is no threat.
				continue
			if Hostility.attacks(side, seen.faction_to(side), seen):
				var where := System.find_for(seen)
				var body := where.body_at(seen.global_position) if where else &""
				side.contact_memory[seen.ship_id] = {"seen": now, "body": body, "faction": seen.faction_to(side).faction_id,
						"position": seen.global_position - (where.body_position(body) if where else Vector3.ZERO),
						"system": String(where.name) if where else ""}
				ThreatMemory.remember(side, seen, where, now)
	var galaxy := Galaxy.find_for(commander_ship)
	var alive: Variant = _ship_ids_in_world(commander_ship)  # A set, or null outside a Galaxy.
	for id: int in side.contact_memory.keys():
		if now - side.contact_memory[id]["seen"] > MEMORY_SECONDS \
				or (alive != null and not alive.has(id)) or _is_at_peace(side, side.contact_memory[id], galaxy):
			side.contact_memory.erase(id)
	ThreatMemory.forget_old(side, now, alive)
	ThreatMemory.forget_peaceful(side, galaxy)


## Whether [param side] would no longer attack the ship of [param sighting] (a contact memory) where it
## saw it, as the one it took it for: their score rose (FactionScores), or the system changed hands.
static func _is_at_peace(side: Faction, sighting: Dictionary, galaxy: Galaxy) -> bool:
	var where := galaxy.zones.get_system(sighting["system"]) if galaxy and sighting.has("faction") else null
	return where != null and not Hostility.attacks_at(side, galaxy.factions.get_by_id(sighting["faction"]), where,
			place_of(where, sighting))


## Where [param sighting] in [param where] (a contact memory, or an INTERCEPT's
## params) is now: "position" from "body", or a point with no body.
static func place_of(where: System, sighting: Dictionary) -> Vector3:
	return where.body_position(sighting.get("body", &"")) + (sighting["position"] as Vector3)


## The threat to [param ship] at [param now] (seconds): the sum over its
## faction's remembered hostile contacts of how fresh each is, from 1 (just
## seen) down to 0.
static func threat_to(ship: Ship, now: float) -> float:
	var side := ship.faction
	if side == null:
		return 0.0
	var threat := 0.0
	for id: int in side.contact_memory:
		var age: float = now - side.contact_memory[id]["seen"]
		if age < MEMORY_SECONDS:
			threat += 1.0 - age / MEMORY_SECONDS
	return threat


## IDs of every ship still in [param ship]'s world (a set), or null outside a
## Galaxy. A destroyed contact is forgotten at once: its pilots saw it go.
static func _ship_ids_in_world(ship: Ship) -> Variant:
	var galaxy := Galaxy.find_for(ship)
	if galaxy == null:
		return null
	var ids := {}
	for system in galaxy.zones.systems():
		for s in system.get_ships():
			if not s.is_queued_for_deletion():
				ids[s.ship_id] = true
	return ids
