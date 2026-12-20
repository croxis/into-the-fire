class_name CrewOrders
extends RefCounted
## Server: crew taking orders, without nodes of its own (the crew and pilot
## trees' tasks call these). An idle NPC scores the open objectives it can do
## and claims the best (the take-orders tree, utility); aboard a carrier with a patrol
## claimed it asks to launch, as a player would (launch_for_orders); at a
## fighter's helm it flies the patrol (fly_orders).
##
## PATROL and INTERCEPT, for the pilots of the posting carrier's air group, or
## for the pilot they were given to outright; DOCK for anyone in a small craft;
## TRAVEL (assigned) for pilots, flown by the travel tree (NpcTravel);
## HYPERSPACE_PATROL as PATROL, flown by its own tree (HyperspacePatrol). A character holds at most one
## claim; the ObjectiveBoard is where it is kept (by pilot ID), so it carries
## over when the pilot moves from carrier to fighter.

## How far away an objective may be before distance counts fully against it.
const FAR_KM := 50.0


## Whether [param character] has behaviour for [param objective].
static func can_do(character: Character, objective: Objective) -> bool:
	match objective.type:
		Objective.Type.PATROL, Objective.Type.HYPERSPACE_PATROL:
			return given_to(character, objective) or flies_for(character, objective)
		Objective.Type.INTERCEPT:
			# Given to this pilot outright, it is followed wherever; taken on its
			# own only by the carrier's air group, within the doctrine's intercept_range.
			if given_to(character, objective):
				return true
			return flies_for(character, objective) and in_engage_range(character, objective)
		Objective.Type.DOCK:
			var ship := character.current_ship
			return ship != null and not ship.is_station and not ship.is_capital
		Objective.Type.TRAVEL:
			# Assigned only for now: commanders post travel in a later slice.
			return objective.audience == Objective.Audience.ASSIGNED and NpcTravel.can_travel(character)
	return false


## Whether [param objective] was given to [param character] outright (by pilot
## ID). Whoever gave it chose them: it needs no air group (owner, 2026-12-15:
## the WaveDirector's Raider pilots, ordered at the target, not their carrier).
static func given_to(character: Character, objective: Objective) -> bool:
	return objective.audience == Objective.Audience.ASSIGNED and objective.assignee_id == character.pilot_id


## Whether [param character] is a fighter pilot of [param objective]'s carrier
## (its anchor_ship_id): in that carrier's air group (AirGroups, owner
## 2026-12-14).
static func flies_for(character: Character, objective: Objective) -> bool:
	var galaxy := Galaxy.find_for(character)
	if galaxy == null:
		return false
	var carrier_id: int = objective.params.get("anchor_ship_id", 0)
	return carrier_id != 0 and galaxy.state.air_groups.carrier_of(character.pilot_id) == carrier_id


## The considerations an NPC weighs an objective by: nearer is better, and so
## is one with more of its slots still open.
static func considerations() -> Array[UtilityConsideration]:
	var near := UtilityConsideration.new()
	near.input = &"distance"
	near.curve = UtilityConsideration.falling(0.1)
	var open := UtilityConsideration.new()
	open.input = &"open_share"
	open.curve = UtilityConsideration.rising(0.5)
	open.weight = 0.5
	return [near, open]


## How much [param character] wants [param objective] (0..1; 0 when it can't).
static func score(character: Character, objective: Objective, galaxy: Galaxy) -> float:
	if not can_do(character, objective):
		return 0.0
	var inputs := {
		"distance": _distance_km(character, objective, galaxy) / FAR_KM,
		"open_share": float(objective.open_slots()) / maxf(1.0, objective.slots),
	}
	return UtilityScorer.score(considerations(), inputs)


## Whether [param objective]'s position (an intercept's last known one) is
## within [param character]'s doctrine intercept_range of its ship, in the same
## system. No doctrine: it engages nothing on its own.
static func in_engage_range(character: Character, objective: Objective) -> bool:
	var doctrine := character.faction.get_doctrine() if character.faction else null
	var ship := character.current_ship
	var here := System.find_for(ship) if ship else null
	if doctrine == null or here == null or String(here.name) != objective.params.get("system", ""):
		return false
	var at: Vector3 = objective.params.get("position", Vector3.INF)
	return ship.global_position.distance_to(at) <= doctrine.intercept_range


## What [param character] takes on is decided by the take-orders tree
## (ai/trees/take_orders.tres): break off a patrol for an intercept, keep a
## held claim, else an order given to it, else the best posted. These are its
## tasks' steps.

## The objective [param character] has claimed (the first), or null.
static func held_claim(character: Character, galaxy: Galaxy) -> Objective:
	var held := galaxy.state.objectives.claimed_by(character.pilot_id)
	return held[0] if not held.is_empty() else null


## A pilot on patrol breaks off for an intercept it can take (in range): its
## patrol let go, the best intercept claimed. Back to the patrol if the board
## refuses it. True when it took the intercept.
static func break_off_for_intercept(character: Character, galaxy: Galaxy) -> bool:
	var patrol := held_claim(character, galaxy)
	if patrol == null or patrol.type != Objective.Type.PATROL or character.faction == null:
		return false
	var board := galaxy.state.objectives
	var engage := _best_of(character, board.open_for(character.faction, galaxy.factions).filter(
			func(o: Objective) -> bool: return o.type == Objective.Type.INTERCEPT), galaxy)
	if engage == null:
		return false
	board.release(patrol.id, character.pilot_id)
	Log.log([character.name, " breaks off ", patrol, " to intercept"], Log.MessageType.INFO)
	if _claim(character, engage, galaxy):
		return true
	_claim(character, patrol, galaxy)  # Couldn't: back to the patrol.
	return false


## Whether [param character] was ordered to man a console (not a ready room):
## it keeps to it and takes no posting.
static func has_console_order(character: Character, galaxy: Galaxy) -> bool:
	return galaxy.state.objectives.assigned_to(character.pilot_id).any(func(o: Objective) -> bool:
			return o.type == Objective.Type.MAN_CONSOLE and not o.params.get("hangar", false))


## Claims the best scored of the orders given to [param character] outright
## that it can carry out (they come before anything posted). True when it did.
static func claim_assigned(character: Character, galaxy: Galaxy) -> bool:
	var options: Array[Objective] = galaxy.state.objectives.assigned_to(character.pilot_id).filter(
			func(o: Objective) -> bool: return can_do(character, o))
	var best := _best_of(character, options, galaxy)
	return best != null and _claim(character, best, galaxy) != null


## Claims the best scored of the open postings [param character] can carry out
## for its faction. True when it did.
static func claim_posted(character: Character, galaxy: Galaxy) -> bool:
	if character.faction == null:
		return false
	var best := _best_of(character, galaxy.state.objectives.open_for(character.faction, galaxy.factions), galaxy)
	return best != null and _claim(character, best, galaxy) != null


## The best scored of [param options] for [param character], or null when it
## can do none.
static func _best_of(character: Character, options: Array, galaxy: Galaxy) -> Objective:
	var best: Objective = null
	var best_score := 0.0
	for o: Objective in options:
		var s := score(character, o, galaxy)
		if s > best_score:
			best = o
			best_score = s
	return best


## Claims [param objective] for [param character]; null when refused.
static func _claim(character: Character, objective: Objective, galaxy: Galaxy) -> Objective:
	var refusal := galaxy.state.objectives.claim(objective.id, character.pilot_id, character.faction,
			galaxy.factions)
	if refusal:
		Log.log([character.name, " could not claim ", objective, ": ", refusal], Log.MessageType.WARNING)
		return null
	Log.log([character.name, " took ", objective, ": ", objective.description], Log.MessageType.INFO)
	return objective


## Aboard a carrier, with a claimed patrol or intercept: launch in a fighter
## (ShipLaunch, the same path as a player's). Returns why not ("" when launched).
static func launch_for_orders(character: Character, galaxy: Galaxy) -> String:
	var held := galaxy.state.objectives.claimed_by(character.pilot_id)
	if held.is_empty() or not held[0].type in [Objective.Type.PATROL, Objective.Type.INTERCEPT,
			Objective.Type.HYPERSPACE_PATROL]:
		return "nothing to fly out for"
	var carrier := character.current_ship
	var console := character.current_console
	if carrier == null or (console != null and console.get_capability(HangarCapability) == null):
		return "not a passenger or in a ready room"
	if carrier.deck.launch_needs_approval():
		carrier.deck.queue_launch(character)  # Once; asked again each think, it stays queued.
		return "waiting for deck control"
	return ShipLaunch.launch(carrier, character, galaxy.ids)


## At a helm, with a claimed patrol, intercept or dock order: hand it to the AI
## pilot (a patrol's route round its anchor, an intercept's last known position,
## or the way into the carrier's bay); once, and again only for a different
## objective or when an intercept's position moves. True when it is flying one.
static func fly_orders(character: Character, galaxy: Galaxy) -> bool:
	var held := galaxy.state.objectives.claimed_by(character.pilot_id)
	_release_old_dock(character, held[0] if not held.is_empty() else null)
	if held.is_empty():
		return false
	var objective := held[0]
	# get_meta's default can't be null (it counts as none), so ask has_meta.
	var flying_to: Variant = character.get_meta(&"flying_to") if character.has_meta(&"flying_to") else null
	if character.get_meta(&"flying_objective", 0) == objective.id and character.ai_pilot.has_orders() \
			and flying_to == objective.params.get("position") \
			and character.get_meta(&"holding_for", 0) != objective.id \
			and not _lost_clearance(character, objective):  # Holding, or lapsed: ask again.
		return true
	character.remove_meta(&"flying_to")
	if objective.type == Objective.Type.INTERCEPT:
		var here := System.find_for(character.current_ship) if character.current_ship else null
		if here == null or String(here.name) != objective.params.get("system", ""):
			return false
		var at: Vector3 = objective.params.get("position", Vector3.ZERO)
		character.ai_pilot.fly_to(at)
		character.set_meta(&"flying_objective", objective.id)
		character.set_meta(&"flying_to", at)
		Log.log([character.name, " intercepting at ", at], Log.MessageType.INFO)
		return true
	if objective.type == Objective.Type.DOCK:
		return _fly_dock(character, objective, galaxy)
	if objective.type != Objective.Type.PATROL:
		return false
	var patrol := objective
	var anchor := _ship_by_id(galaxy, patrol.params.get("system", ""), patrol.params.get("anchor_ship_id", 0))
	if anchor == null:
		return false
	var route: Array[Vector3] = []
	route.assign(patrol.params.get("route", []))
	if route.is_empty():
		return false
	character.ai_pilot.follow(route, true, anchor)
	character.set_meta(&"flying_objective", patrol.id)
	Log.log([character.name, " flying ", patrol, " round ", anchor.name], Log.MessageType.INFO)
	return true


## A DOCK order: ask the carrier's deck control for a clearance (deck control,
## 2026-11-30) and fly into the bay it names; while queued, hold off at the
## nearest bay's approach point, at a spot of its own beside the way in, and ask
## again on each think (holding_for). A clearance that lapsed is asked for again.
static func _fly_dock(character: Character, objective: Objective, galaxy: Galaxy) -> bool:
	var carrier := _ship_by_id(galaxy, objective.params.get("system", ""), objective.params.get("carrier_id", 0))
	var ship := character.current_ship
	if carrier == null or ship == null:
		return false
	var lane := carrier.deck.request_dock(ship)
	character.set_meta(&"docking_for", objective.id)
	character.set_meta(&"docking_at", weakref(carrier))
	if lane == null:
		if character.get_meta(&"holding_for", 0) == objective.id and character.ai_pilot.has_orders():
			return true  # Still holding off, still waiting.
		if not character.ai_pilot.hold_off(carrier, ship.global_position, carrier.deck.hold_slot(ship)):
			return false
		character.set_meta(&"flying_objective", objective.id)
		character.set_meta(&"holding_for", objective.id)
		Log.log([character.name, " holding off ", carrier.name, ", number ", carrier.deck.place_in_queue(ship),
				" to dock"], Log.MessageType.INFO)
		return true
	if not character.ai_pilot.dock(carrier, ship.global_position, lane):
		return false
	character.remove_meta(&"holding_for")
	character.set_meta(&"flying_objective", objective.id)
	Log.log([character.name, " heading home to ", carrier.name, " bay ", lane.name], Log.MessageType.INFO)
	return true


## Whether [param character], flying DOCK order [param objective], is no longer
## cleared for a bay: its clearance lapsed. It once sat in the bay's mouth for good.
static func _lost_clearance(character: Character, objective: Objective) -> bool:
	if objective.type != Objective.Type.DOCK or not character.has_meta(&"docking_at"):
		return false
	var carrier: Ship = (character.get_meta(&"docking_at") as WeakRef).get_ref()
	return carrier != null and carrier.deck.cleared_lane(character.current_ship) == null


## A pilot whose DOCK order went (done, cancelled, replaced by [param objective])
## gives up its clearance or place in the carrier's queue.
static func _release_old_dock(character: Character, objective: Objective) -> void:
	if not character.has_meta(&"docking_for"):
		return
	if objective and objective.id == character.get_meta(&"docking_for"):
		return
	var carrier: Ship = (character.get_meta(&"docking_at") as WeakRef).get_ref()
	if carrier and is_instance_valid(carrier) and character.current_ship:
		carrier.deck.release(character.current_ship)
	character.remove_meta(&"docking_for")
	character.remove_meta(&"docking_at")
	character.remove_meta(&"holding_for")


## Server: the pilots in [param pilot_ids] are aboard [param carrier] now
## (DockingPolicy): their DOCK orders to it are done.
static func docked(carrier: Ship, pilot_ids: Array[int]) -> void:
	var galaxy := carrier.galaxy
	if galaxy == null:
		return
	var board := galaxy.state.objectives
	for id in pilot_ids:
		for o in board.claimed_by(id) + board.assigned_to(id):
			if o.type == Objective.Type.DOCK and o.params.get("carrier_id") == carrier.ship_id:
				board.complete(o.id)


static func _distance_km(character: Character, objective: Objective, galaxy: Galaxy) -> float:
	var anchor := _ship_by_id(galaxy, objective.params.get("system", ""),
			objective.params.get("anchor_ship_id", objective.params.get("carrier_id", 0)))
	var here := character.current_ship
	if anchor == null or here == null:
		return FAR_KM
	if System.find_for(anchor) != System.find_for(here):
		return FAR_KM  # Another system: far, for now.
	# An intercept is as far as where the contact was seen, not its issuer.
	var target: Vector3 = objective.params.get("position", anchor.global_position)
	return here.global_position.distance_to(target) / 1000.0


static func _ship_by_id(galaxy: Galaxy, system_name: String, ship_id: int) -> Ship:
	var system := galaxy.zones.get_system(system_name)
	if system == null:
		return null
	for s in system.get_ships():
		if s.ship_id == ship_id and not s.is_queued_for_deletion():
			return s
	return null
