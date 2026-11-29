class_name Hostility
extends RefCounted
## Who is hostile to whom. Only the arena rule exists so far: in an arena system
## (System.arena, test_system) the wings under one parent are hostile to each
## other, while the parent is neutral to its wings and they to it. Faction
## relations (+-10, Faction.relations) aren't read yet.


## Whether [param a] is hostile to [param b] in a system that is or isn't an
## [param arena]. Nothing is hostile to itself or to "no faction".
static func hostile(a: Faction, b: Faction, arena: bool) -> bool:
	if a == null or b == null or a == b:
		return false
	return arena and a.is_wing and b.is_wing \
			and a.parent_faction != null and a.parent_faction == b.parent_faction
