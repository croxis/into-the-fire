class_name Borders
extends RefCounted
## Who controls a system (System.claimed_by_id), and where two sides share a border: a tachyon
## beam that runs directly between a system of each (owner, 2026-12-30). A neutral system
## between them is no border. Sides are top-level factions: what one of a side's claims is all of theirs.
##
## Beams are the server's alone (fog of war), so clients are told only which sides share a border
## (System.borders, WorldReplicator): for them all of hyperspace is disputed.


## Whether [param side], or another of its side, claims [param system].
static func controls(system: System, side: Faction) -> bool:
	if system == null or side == null:
		return false
	var claimant := _claimant(system, side)
	return claimant != null and claimant.top_faction == side.top_faction


## Whether [param at] in [param system] (hyperspace) is on a beam between a system of [param a]'s
## side and one of [param b]'s.
static func is_disputed(system: System, at: Vector3, a: Faction, b: Faction) -> bool:
	if _pair(a, b) in system.borders:
		return true
	for beam in system.beams.beams_at(at):
		if _joins(beam, a, b):
			return true
	return false


## Whether the sides of [param a] and [param b] share a border in [param hyperspace].
static func are_neighbours(hyperspace: System, a: Faction, b: Faction) -> bool:
	return _pair(a, b) in pairs(hyperspace)


## Every pair of sides that share a border in [param hyperspace], as their IDs, lower first.
static func pairs(hyperspace: System) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for beam in hyperspace.beams.list():
		var one := system_at(beam[0])
		var other := system_at(beam[1])
		if one == null or other == null:
			continue
		var galaxy := Galaxy.find_for(hyperspace)
		var a := galaxy.factions.get_by_id(one.claimed_by_id) if galaxy else null
		var b := galaxy.factions.get_by_id(other.claimed_by_id) if galaxy else null
		if a and b and a.top_faction != b.top_faction and not _pair(a, b) in out:
			out.append(_pair(a, b))
	return out


## Server: the system nav beacon [param beacon] marks, or null.
static func system_at(beacon: Variant) -> System:
	if not is_instance_valid(beacon):
		return null
	var route := (beacon as SpaceObject).get_component(BeaconRoute) as BeaconRoute
	return route.system if route and is_instance_valid(route.system) else null


static func _joins(beam: Array, a: Faction, b: Faction) -> bool:
	var one := system_at(beam[0])
	var other := system_at(beam[1])
	return (controls(one, a) and controls(other, b)) or (controls(one, b) and controls(other, a))


static func _claimant(system: System, side: Faction) -> Faction:
	var registry: FactionRegistry = side.registry.get_ref() if side.registry else null
	return registry.get_by_id(system.claimed_by_id) if registry else null


static func _pair(a: Faction, b: Faction) -> Vector2i:
	return FactionRegistry.pair(a.top_faction.faction_id, b.top_faction.faction_id)
