class_name Hostility
extends RefCounted
## Who is hostile to whom.
##
## - Relations (Faction.relations, -10..10 by faction ID): two factions are
##   hostile when either one's standing toward the other is below 0. A
##   standing toward a faction covers the factions below it, and a faction
##   inherits its parent's standings, its own
##   overriding them: within one faction's lookup the most specific entry wins.
##   Across the two, any negative wins: a friendly standing can't cancel the
##   other side's hostility. Scenarios can't set relations along one line of
##   the tree (ScenarioLoader.validate): a parent and its children never fight.
## - Arena (System.arena: Ran in PvP; owner, 2026-12-16): the wings of one
##   carrier's air group are hostile to each other, NPC or player alike
##   (hostile_to: by pilot, as wings are no factions). The carrier and its staff
##   are in no wing: neutral to all of them. Factions alone never meet the
##   arena rule: hostile() is relations only.


## Whether factions [param a] and [param b] are hostile, by their relations.
## Nothing is hostile to itself or to "no faction". The arena rule is by pilot
## (hostile_to), not here.
static func hostile(a: Faction, b: Faction) -> bool:
	if a == null or b == null or a == b:
		return false
	return standing(a, b) < 0 or standing(b, a) < 0


## [param a]'s standing toward [param b] (-10..10; 0 when it has none): its
## own or inherited entry for [param b], else for the nearest faction above
## [param b] that has one.
static func standing(a: Faction, b: Faction) -> int:
	var toward := b
	while toward:
		var id := toward.faction_id
		var whose := a
		while whose:
			if whose.relations.has(id):
				return int(whose.relations[id])
			whose = whose.parent_faction
		toward = toward.parent_faction
	return 0


## Whether [param ship] is hostile to [param pilot] in a system that is or
## isn't an [param arena]: the faction they take it for (faction_to) is
## hostile to theirs (hostile), or, in an
## arena, its fighter pilot flies in another wing of the same carrier's air group
## (Character.wing_carrier_id, wing). Works on clients too: the wing fields
## replicate. No pilot: nothing is.
static func hostile_to(pilot: Character, ship: SpaceObject, arena: bool) -> bool:
	if pilot == null or ship == null:
		return false
	if hostile(pilot.faction, ship.faction_to(pilot.faction)):
		return true
	if not arena or pilot.wing_carrier_id == 0:
		return false
	var theirs := wing_pilot(ship)
	return theirs != null and theirs.wing_carrier_id == pilot.wing_carrier_id and theirs.wing != pilot.wing


## The pilot whose wing is [param ship]'s, or null: a fighter's pilot, if they
## fly in a wing. A carrier, station or capital ship is no wing's, whoever is
## aboard (pilots docked there are crew too).
static func wing_pilot(ship: SpaceObject) -> Character:
	if not ship is Ship or (ship as Ship).is_station or (ship as Ship).is_capital:
		return null
	for c: Character in (ship as Ship).get_crew():
		if not c.is_queued_for_deletion() and c.wing_carrier_id != 0:
			return c
	return null
