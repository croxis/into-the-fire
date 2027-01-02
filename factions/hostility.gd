class_name Hostility
extends RefCounted
## Who attacks whom, and where (owner, 2026-12-30: documentation/factions.md).
##
## - Scores: each pair of factions shares one number (FactionRegistry.set_score), 0 neutral.
##   War comes from it alone, in steps:
##   - CLAIMS (-10) or lower: a side attacks the other's ships in systems it controls (Borders.controls).
##   - BORDER (-20) or lower: both also do on a tachyon beam between a system of each.
##   - WAR (-30) or lower: everywhere.
##   So it is asked at a place, a ship or station there, and at the first step the answer
##   depends on who asks: attacks(a, b) isn't attacks(b, a).
##   A score covers the factions below both, and one of their own beats it (score).
## - Fighting back: whoever hits a ship may be shot at from it for a while, whatever the score
##   (DamageLog.was_hit_by). A client knows it of its own player's ship.
## - Arena (System.arena: Ran in PvP; owner, 2026-12-16): the wings of one
##   carrier's air group are hostile to each other, NPC or player alike
##   (hostile_to: by pilot, as wings are no factions). The carrier and its staff
##   are in no wing: neutral to all of them. Factions alone never meet the arena rule.

const CLAIMS := -10
const BORDER := -20
const WAR := -30


## The score [param a] and [param b] share, 0 with none: their own, else that of the nearest
## factions above them that have one (of two as near, the lower).
static func score(a: Faction, b: Faction) -> int:
	var from := deciding_pair(a, b)
	return 0 if from == Vector2i.ZERO else int((a.registry.get_ref() as FactionRegistry).own_score(from.x, from.y))


## The pair whose score is that of [param a] and [param b] (score), as FactionRegistry.pair: they
## themselves, or factions above them. Zero: none has one.
static func deciding_pair(a: Faction, b: Faction) -> Vector2i:
	if a == null or b == null or a == b:
		return Vector2i.ZERO
	var registry: FactionRegistry = a.registry.get_ref() if a.registry else null
	if registry == null:
		return Vector2i.ZERO
	var from := Vector2i.ZERO
	var best := 0
	var best_steps := 0x7fffffff
	var mine := a
	var up := 0
	while mine:
		var theirs := b
		var steps := up
		while theirs and steps <= best_steps:
			var own: Variant = registry.own_score(mine.faction_id, theirs.faction_id)
			if own != null:
				if steps < best_steps or own < best:
					best = own
					from = FactionRegistry.pair(mine.faction_id, theirs.faction_id)
				best_steps = steps
				break
			theirs = theirs.parent_faction
			steps += 1
		mine = mine.parent_faction
		up += 1
	return from


## Whether [param a] and [param b] fight wherever they meet.
static func at_war(a: Faction, b: Faction) -> bool:
	return score(a, b) <= WAR


## Whether [param a] attacks [param b]'s ships on sight where [param here] is (null: in neutral space).
static func attacks(a: Faction, b: Faction, here: SpaceObject) -> bool:
	var s := score(a, b)
	if s > CLAIMS or s <= WAR:
		return s <= WAR  # Wherever it is.
	var system := System.find_for(here) if here else null
	return system != null and attacks_at(a, b, system, here.global_position)


## The same at [param at] in [param system]: for a place nobody need be at now, such as a remembered one.
static func attacks_at(a: Faction, b: Faction, system: System, at: Vector3) -> bool:
	var s := score(a, b)
	if s > CLAIMS:
		return false
	if s <= WAR:
		return true
	if Borders.controls(system, a):
		return true
	return s <= BORDER and Borders.is_disputed(system, at, a, b)


## Whether either of [param a] and [param b] attacks the other where [param here] is.
static func hostile(a: Faction, b: Faction, here: SpaceObject) -> bool:
	return attacks(a, b, here) or attacks(b, a, here)


## Whether [param pilot] may shoot at [param ship] on sight, in a system that is or isn't an
## [param arena]: their faction attacks the one they take it for (faction_to) there, it hit the
## ship they are aboard, or, in an arena, it is a rival wing's (is_rival).
## No pilot: nobody does.
static func hostile_to(pilot: Character, ship: SpaceObject, arena: bool) -> bool:
	if pilot == null or ship == null:
		return false
	return attacks(pilot.faction, ship.faction_to(pilot.faction), ship) or hit_first(pilot, pilot.current_ship, ship) \
			or (arena and is_rival(pilot, ship))


## Whether [param ship] is a danger to [param pilot]: the faction they take it for attacks
## theirs there, or as in hostile_to it hit them, or is a rival.
static func threatens(ship: SpaceObject, pilot: Character, arena: bool) -> bool:
	if pilot == null or ship == null:
		return false
	return attacks(ship.faction_to(pilot.faction), pilot.faction, ship) or hit_first(pilot, pilot.current_ship, ship) \
			or (arena and is_rival(pilot, ship))


## Whether [param ship]'s fighter pilot flies in another wing of [param pilot]'s own carrier's
## air group (Character.wing_carrier_id, wing). Works on clients too: the wing fields replicate.
static func is_rival(pilot: Character, ship: SpaceObject) -> bool:
	if pilot.wing_carrier_id == 0:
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


## Whether [param ship] hit [param mine], the ship [param pilot] is aboard or guards, a
## while ago at most (DamageLog), in no war that is over (FactionScores). Never one of the pilot's own side, as far as they know.
static func hit_first(pilot: Character, mine: Ship, ship: SpaceObject) -> bool:
	if mine == null or not mine.damage_log.was_hit_by(ship.ship_id) or FactionScores.is_forgiven(mine, ship):
		return false
	var theirs := ship.faction_to(pilot.faction)
	return theirs == null or pilot.faction == null or theirs.top_faction != pilot.faction.top_faction
