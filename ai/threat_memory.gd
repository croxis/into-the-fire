class_name ThreatMemory
extends RefCounted
## Which systems had hostiles, as each faction's commanders remember it
## (Faction.system_threats). Server; ThreatAssessment.observe feeds it once a
## second with what the side's ships' sensors see (fog of war: nothing else).
##
## Apart from a contact's own memory (Faction.contact_memory, 60 s, the HUD
## ghost's), because help from another system takes minutes to arrive (owner,
## 2026-12-16). A hostile is remembered until it is seen elsewhere, seen
## destroyed, looked for and not found (HuntSearch), its side is an enemy there no more
## (forget_peaceful), or FORGET_SECONDS pass.
##
## Where it was is kept relative to the system's jump gate: Sol's gate and
## stations ride rails round Io at kilometres a second, so a point in the
## system's own space is left behind at once. Reinforcements come out of that
## gate, so what is further than REACH from it is not remembered here: the
## Sandbox's Europa is hours away from it.

## How long a hostile nobody has seen since still matters, seconds.
const FORGET_SECONDS := 1200.0
## How far from the gate reinforcements go, m: Proxima Station is 300 km from its
## gate, and what attacks it may be 100 km further out.
const REACH := 400000.0


## [param contact], hostile to [param side], is seen in [param where] at [param now].
static func remember(side: Faction, contact: Ship, where: System, now: float) -> void:
	_forget(side, contact.ship_id)
	var galaxy := Galaxy.find_for(contact)
	if where and galaxy and where == galaxy.zones.hyperspace():
		if not contact.is_capital:
			side.hyperspace_threats[contact.ship_id] = {"seen": now, "faction": contact.faction_to(side).faction_id}
		return
	var gate := gate_of(where) if where else null
	if gate == null:
		return
	var local := PatrolRoute.anchor_frame(gate).affine_inverse() * contact.global_position
	if local.length() <= REACH:
		side.system_threats.get_or_add(String(where.name), {})[contact.ship_id] = {"seen": now, "local": local,
				"faction": contact.faction_to(side).faction_id,
				"warship": contact.is_capital and not contact.is_station and CargoAlarm.is_armed(contact)}


## Forgets what no longer matters at [param now]. [param alive]: the IDs of the
## ships in the world (a set), or null when not known. One that is gone is
## forgotten only if it was seen moments before (its side saw it go); else its
## side can't know.
static func forget_old(side: Faction, now: float, alive: Variant) -> void:
	for system: String in side.system_threats.keys():
		var threats: Dictionary = side.system_threats[system]
		for id: int in threats.keys():
			var age: float = now - threats[id]["seen"]
			if age > FORGET_SECONDS or (alive != null and not alive.has(id) \
					and age <= ThreatAssessment.MEMORY_SECONDS):
				threats.erase(id)
		if threats.is_empty():
			side.system_threats.erase(system)
	for id: int in side.hyperspace_threats.keys():
		var age: float = now - side.hyperspace_threats[id]["seen"]
		if age > FORGET_SECONDS or (alive != null and not alive.has(id) and age <= ThreatAssessment.MEMORY_SECONDS):
			side.hyperspace_threats.erase(id)


## Forgets those that [param side] would no longer attack where they were, as the factions it took
## them for: their score rose (FactionScores), or the system changed hands. In hyperspace it
## keeps no places, so at a score for borders (Hostility.BORDER) they still count if the two share one.
static func forget_peaceful(side: Faction, galaxy: Galaxy) -> void:
	if galaxy == null:
		return
	for title: String in side.system_threats.keys():
		var where := galaxy.zones.get_system(title)
		var threats: Dictionary = side.system_threats[title]
		for id: int in threats.keys():
			if where and threats[id].has("faction") and not Hostility.attacks_at(side,
					galaxy.factions.get_by_id(threats[id]["faction"]), where, Vector3.ZERO):
				threats.erase(id)
		if threats.is_empty():
			side.system_threats.erase(title)
	for id: int in side.hyperspace_threats.keys():
		var theirs := galaxy.factions.get_by_id(side.hyperspace_threats[id]["faction"])
		var score := Hostility.score(side, theirs)
		var hyperspace := galaxy.zones.hyperspace()
		if score > Hostility.BORDER or (score > Hostility.WAR and hyperspace
				and not Borders.are_neighbours(hyperspace, side, theirs)):
			side.hyperspace_threats.erase(id)


## Whether [param side] remembers hostile small craft in hyperspace.
static func in_hyperspace(side: Faction) -> bool:
	return not side.hyperspace_threats.is_empty()


## The hostiles [param side] remembers in the system named [param system], by
## ship ID: {"seen": seconds, "local": place relative to its gate, "warship": an armed
## capital ship}. Read only.
static func threats_in(side: Faction, system: String) -> Dictionary:
	return side.system_threats.get(system, {})


## Whether [param side] remembers a hostile warship within [param radius] m of the gate of the
## system named [param system].
static func warship_by_gate(side: Faction, system: String, radius: float) -> bool:
	return threats_in(side, system).values().any(func(seen: Dictionary) -> bool:
			return seen["warship"] and (seen["local"] as Vector3).length() <= radius)


## [param side] has looked within [param radius] of [param local] in
## [param system] and found nothing: hostiles last seen there are gone.
static func searched(side: Faction, system: String, local: Vector3, radius: float) -> void:
	var threats := threats_in(side, system)
	for id: int in threats.keys():
		if (threats[id]["local"] as Vector3).distance_to(local) <= radius:
			threats.erase(id)
	if threats.is_empty():
		side.system_threats.erase(system)


## The jump gate of [param system], or null.
static func gate_of(system: System) -> SpaceObject:
	for o in system.get_objects():
		if not o.is_queued_for_deletion() and o.get_component(JumpGateControl):
			return o
	return null


static func _forget(side: Faction, id: int) -> void:
	side.hyperspace_threats.erase(id)
	for system: String in side.system_threats.keys():
		side.system_threats[system].erase(id)
		if side.system_threats[system].is_empty():
			side.system_threats.erase(system)
