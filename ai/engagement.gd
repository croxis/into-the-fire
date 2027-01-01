class_name Engagement
extends RefCounted
## Server: which hostile an NPC pilot fights on its own, without an order
## (owner, 2026-11-29: doctrine intercept_range is the farthest a faction's
## NPCs engage hostiles automatically). Thought about twice a second by the
## pilot tree's fight tree (ai/trees/fight.tres): its conditions say why a pilot
## isn't fighting (is_fighter, a doctrine, retreating, going_home), its tasks
## pick and engage the target (nearest_hostile); the AI pilot aims each time
## it steers and fires each tick (AiPilot.engage, wants_fire), its shots going the players' way.
##
## Only what its side sees counts: the picture its player would be given
## (FogOfWar.view_of: the side's shared picture, its covert wing's if it is in
## one, its own ship's detections; never what a covert wing alone sees). Only
## ships hostile to the pilot (Hostility.hostile_to: their faction, or in an
## arena another wing of their air group). Nothing while its hull
## is below the doctrine's retreat_when_hull_percent (survival above orders),
## nor while it holds a DOCK order (a recall brings it home) or flies cargo. Fighters only for
## now: capital ships and stations have turrets to come.


## Whether [param character] is a fighter pilot: in a ship that is neither a
## station nor a capital ship (they have turrets to come), of a faction.
static func is_fighter(character: Character) -> bool:
	var ship := character.current_ship
	return ship != null and character.faction != null and not ship.is_station and not ship.is_capital


## The ship [param character] should fight now, or null: [param current] while
## it still qualifies (no flipping between two), else the nearest that does.
## Null for one that may not fight at all (the fight tree asks that first, in
## conditions, to show why; this is the same rules in one query).
static func pick_target(character: Character, current: Ship = null) -> Ship:
	if not is_fighter(character):
		return null
	var doctrine := character.faction.get_doctrine()
	var galaxy := Galaxy.find_for(character.current_ship)
	if doctrine == null or retreating(character.current_ship, doctrine) or galaxy == null \
			or going_home(character, galaxy):
		return null
	return nearest_hostile(character, current)


## The nearest hostile in the pilot's side's picture within doctrine
## intercept_range of its ship, in its system; [param current] while it still
## qualifies. For an escort, only near its charge (EscortDuty.LEASH); on a raid, what
## the raid is after (RaidDuty.target_for); in a wing somebody leads, what its orders say
## (WingDuty). Null with none, or without a doctrine, system or galaxy.
static func nearest_hostile(character: Character, current: Ship = null) -> Ship:
	var ship := character.current_ship
	var doctrine := character.faction.get_doctrine() if character.faction else null
	var system := System.find_for(ship) if ship else null
	var galaxy := Galaxy.find_for(ship) if ship else null
	if doctrine == null or system == null or galaxy == null:
		return null
	var raid := RaidDuty.held_by(character, galaxy)
	if raid:
		return RaidDuty.target_for(character, galaxy, raid, current)
	var scouting := CommanderRaid.is_scouting(character, galaxy)
	var told := WingDuty.given_to(character, galaxy)
	var ordered := WingDuty.target_for(character, galaxy, told) if told else null
	if ordered:
		return ordered
	var leash := WingDuty.leash(character, galaxy, told) if told else _escort_leash(character, galaxy)
	if leash and leash.system != system:
		return null
	var guarded := WingDuty.covered_by(character, galaxy, told)
	if guarded == null:
		guarded = EscortDuty.guards(character, galaxy)
	var here := ship.global_position
	var best: Ship = null
	var best_distance := INF
	for seen in seen_by_side(character, galaxy):
		# The cheap questions first: most ships seen are too far off, or friends.
		if System.find_for(seen) != system:
			continue
		var d := here.distance_to(seen.global_position)
		if d > doctrine.intercept_range or (d >= best_distance and seen != current):
			continue
		if not Hostility.hostile_to(character, seen, system.arena) \
				and not Hostility.hit_first(character, guarded, seen):  # Its escort fights back for it.
			continue
		if scouting and RaidDuty.is_cargo_ship(seen):
			continue  # It watches them; the raid does the shooting.
		if leash and seen.global_position.distance_to(leash.at) > EscortDuty.LEASH:
			continue
		if seen == current:
			return current
		best = seen
		best_distance = d
	return best


## As WingDuty.leash, for a ship's escort; empty for anyone else.
static func _escort_leash(character: Character, galaxy: Galaxy) -> Dictionary:
	var guarded := EscortDuty.guards(character, galaxy)
	return {"system": System.find_for(guarded), "at": guarded.global_position} if guarded else {}


## Whether [param ship]'s hull is below [param doctrine]'s retreat line.
static func retreating(ship: Ship, doctrine: FactionDoctrine) -> bool:
	return doctrine.retreat_when_hull_percent > 0.0 and ship.max_health > 0 \
			and float(ship.health) / ship.max_health < doctrine.retreat_when_hull_percent


## Whether [param character] holds an order that comes before any fight
## (claimed or assigned): DOCK, or a CARGO_RUN, whose shuttle has no guns.
static func going_home(character: Character, galaxy: Galaxy) -> bool:
	var board := galaxy.state.objectives
	for o in board.claimed_by(character.pilot_id) + board.assigned_to(character.pilot_id):
		if o.type in [Objective.Type.DOCK, Objective.Type.CARGO_RUN]:
			return true
	return false


## The other ships [param character] knows of now: its player's fog-of-war
## picture (FogOfWar.view_of), but with [param any_range] from any distance in hyperspace too, as NPCs do.
## Untyped: a freed ship can still be listed until the next sensor scan.
static func seen_by_side(character: Character, galaxy: Galaxy, any_range := true) -> Array[Ship]:
	var seen: Array[Ship] = []
	if galaxy.fog == null:
		return seen
	for s in galaxy.fog.view_of(character, {}, any_range)["picture"]:
		if is_instance_valid(s) and s is Ship and not s.is_queued_for_deletion() \
				and s.faction != null and s != character.current_ship:
			seen.append(s)
	return seen
