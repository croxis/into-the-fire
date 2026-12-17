class_name Engagement
extends RefCounted
## Server: which hostile an NPC pilot fights on its own, without an order
## (owner, 2026-11-29: doctrine intercept_range is the farthest a faction's
## NPCs engage hostiles automatically). Thought about once a second by the
## pilot tree (EngageHostiles); the AI pilot aims and fires each tick
## (AiPilot.engage, wants_fire), its shots going the players' way.
##
## Only what its side sees counts: the picture its player would be given
## (FogOfWar.view_of: the side's shared picture, its covert wing's if it is in
## one, its own ship's detections; never what a covert wing alone sees). Only
## ships hostile to the pilot (Hostility.hostile_to: their faction, or in an
## arena another wing of their air group). Nothing while its hull
## is below the doctrine's retreat_when_hull_percent (survival above orders),
## nor while it holds a DOCK order (a recall brings it home). Fighters only for
## now: capital ships and stations have turrets to come.


## The ship [param character] should fight now, or null: [param current] while
## it still qualifies (no flipping between two), else the nearest that does.
static func pick_target(character: Character, current: Ship = null) -> Ship:
	var ship := character.current_ship
	var faction := character.faction
	if ship == null or faction == null or ship.is_station or ship.is_capital:
		return null
	var doctrine := faction.get_doctrine()
	if doctrine == null or retreating(ship, doctrine):
		return null
	var system := System.find_for(ship)
	var galaxy := Galaxy.find_for(ship)
	if system == null or galaxy == null or going_home(character, galaxy):
		return null
	var best: Ship = null
	var best_distance := INF
	for seen in seen_by_side(character, galaxy):
		if not Hostility.hostile_to(character, seen, system.arena) or System.find_for(seen) != system:
			continue
		var d := ship.global_position.distance_to(seen.global_position)
		if d > doctrine.intercept_range:
			continue
		if seen == current:
			return current
		if d < best_distance:
			best = seen
			best_distance = d
	return best


## Picks [param character]'s target and hands it to its AI pilot, or stands it
## down when there is none. True while it is fighting.
static func think(character: Character) -> bool:
	var pilot := character.ai_pilot
	var current := pilot.engaged_target()
	var target := pick_target(character, current)
	if target == null:
		if current:
			Log.log([character.name, " breaks off from ", current.name], Log.MessageType.INFO)
		elif pilot.is_engaging():
			Log.log([character.name, "'s target is gone"], Log.MessageType.INFO)
		pilot.disengage()
		return false
	if target != current:
		pilot.engage(target)
		Log.log([character.name, " engages ", target.name], Log.MessageType.INFO)
	return true


## Whether [param ship]'s hull is below [param doctrine]'s retreat line.
static func retreating(ship: Ship, doctrine: FactionDoctrine) -> bool:
	return doctrine.retreat_when_hull_percent > 0.0 and ship.max_health > 0 \
			and float(ship.health) / ship.max_health < doctrine.retreat_when_hull_percent


## Whether [param character] holds a DOCK order (claimed or assigned).
static func going_home(character: Character, galaxy: Galaxy) -> bool:
	var board := galaxy.state.objectives
	for o in board.claimed_by(character.pilot_id) + board.assigned_to(character.pilot_id):
		if o.type == Objective.Type.DOCK:
			return true
	return false


## The other ships [param character] knows of now: its player's fog-of-war
## picture (FogOfWar.view_of). Untyped: a freed ship can still be listed until
## the next sensor scan.
static func seen_by_side(character: Character, galaxy: Galaxy) -> Array[Ship]:
	var seen: Array[Ship] = []
	if galaxy.fog == null:
		return seen
	for s in galaxy.fog.view_of(character)["picture"]:
		if is_instance_valid(s) and s is Ship and not s.is_queued_for_deletion() \
				and s.faction != null and s != character.current_ship:
			seen.append(s)
	return seen
