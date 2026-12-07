class_name Hostility
extends RefCounted
## Who is hostile to whom.
##
## - Relations (Faction.relations, -10..10 by faction ID): two factions are
##   hostile when either one's standing toward the other is below 0. A
##   standing toward a faction covers the factions below it, and a faction
##   inherits its parent's standings (Faction.get_inherited_standings), its own
##   overriding them: within one faction's lookup the most specific entry wins.
##   Across the two, any negative wins: a friendly standing can't cancel the
##   other side's hostility. Scenarios can't set relations along one line of
##   the tree (ScenarioLoader.validate): a parent and its wings never fight.
## - Arena (System.arena: test_system, the playtest's Ran): the wings under one parent are hostile
##   to each other, while the parent is neutral to its wings and they to it.


## Whether [param a] and [param b] are hostile in a system that is or isn't an
## [param arena]. Nothing is hostile to itself or to "no faction".
static func hostile(a: Faction, b: Faction, arena: bool) -> bool:
	if a == null or b == null or a == b:
		return false
	if arena and a.is_wing and b.is_wing and a.parent_faction != null \
			and a.parent_faction == b.parent_faction:
		return true
	return standing(a, b) < 0 or standing(b, a) < 0


## [param a]'s standing toward [param b] (-10..10; 0 when it has none): its
## own or inherited entry for [param b], else for the nearest faction above
## [param b] that has one.
static func standing(a: Faction, b: Faction) -> int:
	var standings := a.get_inherited_standings()
	var f := b
	while f:
		if standings.has(f.faction_id):
			return int(standings[f.faction_id])
		f = f.parent_faction
	return 0
