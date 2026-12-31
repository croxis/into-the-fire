class_name CrewOrders
extends RefCounted
## Server: crew taking orders, without nodes of its own (the crew and pilot
## trees' tasks call these). An idle NPC scores the open objectives it can do
## and claims the best (the take-orders tree, utility); aboard a carrier with a patrol
## claimed it asks to launch, as a player would (launch_for_orders); at a
## fighter's helm it flies what it holds (the fly-orders tree).
##
## PATROL and INTERCEPT, for the pilots of the posting carrier's air group, or
## for the pilot they were given to outright; DOCK for anyone in a small craft;
## TRAVEL (assigned) for pilots, flown by the travel tree (NpcTravel);
## HYPERSPACE_PATROL and REINFORCE as PATROL, each flown by its own tree
## (HyperspacePatrol, CommanderReinforce); CARGO_RUN (assigned) for a station's
## NPC pilots (CargoRun); ESCORT for the air group's pilots picked for it (EscortDuty); RAID and SCOUT the same (RaidDuty, CommanderRaid),
## LED_WING too (LedWings: nobody else may take one, so can_do doesn't know it). HOLD_STATION (assigned) for a carrier's helm is flown by
## KeepOffBeacons (CommanderProwl), not taken here. A character holds at most one
## claim; the ObjectiveBoard is where it is kept (by pilot ID), so it carries
## over when the pilot moves from carrier to fighter.

## How far away an objective may be before distance counts fully against it.
const FAR_KM := 50.0
## How long NPCs leave a new mission, or a reopened slot, to the players (owner's playtest, 2026-12-27;
## #90): they took every patrol about a second after it was posted.
const PLAYERS_FIRST_SECONDS := 30.0
## The orders a pilot aboard a carrier launches for.
const LAUNCH_TYPES: Array[Objective.Type] = [Objective.Type.PATROL, Objective.Type.INTERCEPT,
		Objective.Type.HYPERSPACE_PATROL, Objective.Type.REINFORCE, Objective.Type.CARGO_RUN,
		Objective.Type.ESCORT, Objective.Type.RAID, Objective.Type.SCOUT, Objective.Type.LED_WING]
## The missions that wait: routine ones. Intercepts, escorts, reinforcements,
## raids and their scouts are urgent and are taken at once.
const PLAYERS_FIRST_TYPES: Array[Objective.Type] = [Objective.Type.PATROL, Objective.Type.HYPERSPACE_PATROL]


## Whether [param character] has behaviour for [param objective].
static func can_do(character: Character, objective: Objective) -> bool:
	if objective.is_for_players():
		return false
	match objective.type:
		Objective.Type.PATROL, Objective.Type.HYPERSPACE_PATROL, Objective.Type.REINFORCE, Objective.Type.ESCORT, \
				Objective.Type.RAID, Objective.Type.SCOUT:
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
		Objective.Type.CARGO_RUN:
			return given_to(character, objective) and not character.is_player()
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
	if not objective.params.has("position"):
		return false
	var at := ThreatAssessment.place_of(here, objective.params)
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
	var engage := _best_of(character, board.open_for(character.faction, galaxy.factions,
			character.wing_carrier_id).filter(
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
## for its faction, but for those still left to the players. True when it did.
static func claim_posted(character: Character, galaxy: Galaxy) -> bool:
	if character.faction == null:
		return false
	var options := galaxy.state.objectives.open_for(character.faction, galaxy.factions,
			character.wing_carrier_id).filter(
			func(o: Objective) -> bool: return not _left_to_players(o, galaxy))
	var best := _best_of(character, options, galaxy)
	return best != null and _claim(character, best, galaxy) != null


## Whether NPCs still leave [param objective] to the players: a routine mission,
## new, that some player could take now. With none who could, waiting would only
## leave it undone.
static func _left_to_players(objective: Objective, galaxy: Galaxy) -> bool:
	if not objective.type in PLAYERS_FIRST_TYPES \
			or NetworkTime.tick - objective.posted_tick >= PLAYERS_FIRST_SECONDS * NetworkTime.tickrate:
		return false
	return galaxy.zones.characters().any(
			func(c: Character) -> bool: return _player_could_take(c, objective, galaxy))


## Whether [param character] is a player who would be let take [param objective]
## now: at their machine, holding nothing else, and passing what
## WorldReplicator.claim_for_peer and the board check.
static func _player_could_take(character: Character, objective: Objective, galaxy: Galaxy) -> bool:
	if not character.is_player() or not character.player_connected or character.is_queued_for_deletion() \
			or character.faction == null:
		return false
	var board := galaxy.state.objectives
	if not board.claimed_by(character.pilot_id).is_empty():
		return false
	if objective.type == Objective.Type.PATROL and galaxy.patrol_shifts.must_dock(character):
		return false
	return objective in board.open_for(character.faction, galaxy.factions, character.wing_carrier_id,
			null, true)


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
			galaxy.factions, character.wing_carrier_id)
	if refusal:
		Log.log([character.name, " could not claim ", objective, ": ", refusal], Log.MessageType.WARNING)
		return null
	Log.log([character.name, " took ", objective, ": ", objective.description], Log.MessageType.INFO)
	return objective


## Aboard a carrier, with a claimed patrol or intercept: launch in a fighter
## (ShipLaunch, the same path as a player's), the stored ship [param craft_id]
## its task picked (ShipLaunch.choose_craft; 0: the first it may take).
## A CARGO_RUN flies its own shuttle, whatever was picked. Returns why not ("" when launched).
static func launch_for_orders(character: Character, galaxy: Galaxy, craft_id := 0) -> String:
	var held := galaxy.state.objectives.claimed_by(character.pilot_id)
	if held.is_empty() or not held[0].type in LAUNCH_TYPES:
		return "nothing to fly out for"
	if held[0].type == Objective.Type.ESCORT and EscortDuty.is_over(galaxy, held[0]):
		EscortDuty.finish(galaxy, held[0])
		return "its charge is home, or gone"
	if held[0].type == Objective.Type.RAID and RaidDuty.is_over(galaxy, held[0]):
		RaidDuty.finish(galaxy, held[0])
		return "the raid is over"
	if held[0].type == Objective.Type.CARGO_RUN:
		craft_id = held[0].params.craft_id
		if craft_id == 0:
			return "no shuttle picked"  # 0 would launch any ship it may take.
	elif craft_id == ShipLaunch.NO_FIGHTER:
		return "no fighter left"  # It waits for one to dock, or to be replaced.
	var carrier := character.current_ship
	var console := character.current_console
	if carrier == null or (console != null and console.get_capability(HangarCapability) == null):
		return "not a passenger or in a ready room"
	if carrier.deck.launch_needs_approval():
		carrier.deck.queue_launch(character, craft_id)  # Once; asked again each think, it stays queued.
		return "waiting for deck control"
	return ShipLaunch.launch(carrier, character, galaxy.ids, craft_id)


## What a pilot does with the order it holds, at a helm, is the fly-orders tree
## (ai/trees/fly_orders.tres); these are its tasks' steps.

## Where [param character] flies for INTERCEPT [param objective]: its last known
## position, where its body has got to; null when the character is not in that system.
static func intercept_point(character: Character, objective: Objective) -> Variant:
	var here := System.find_for(character.current_ship) if character.current_ship else null
	if here == null or String(here.name) != objective.params.get("system", ""):
		return null
	return ThreatAssessment.place_of(here, objective.params) if objective.params.has("position") \
			else Vector3.ZERO


## PATROL [param objective]'s anchor ship and route (relative to it): {"anchor",
## "route"}, or empty when the anchor is gone or there is no route.
static func patrol_of(galaxy: Galaxy, objective: Objective) -> Dictionary:
	var anchor := ship_by_id(galaxy, objective.params.get("system", ""), objective.params.get("anchor_ship_id", 0))
	var route: Array[Vector3] = []
	route.assign(objective.params.get("route", []))
	if anchor == null or route.is_empty():
		return {}
	return {"anchor": anchor, "route": route}


## The carrier DOCK [param objective] sends a pilot home to, or the station a
## CARGO_RUN docks at next; null for none.
static func dock_carrier(galaxy: Galaxy, objective: Objective) -> Ship:
	if objective.type == Objective.Type.CARGO_RUN:
		return CargoRun.destination(galaxy, objective)
	return ship_by_id(galaxy, objective.params.get("system", ""), objective.params.get("carrier_id", 0))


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
	var anchor := ship_by_id(galaxy, objective.params.get("system", ""),
			objective.params.get("anchor_ship_id", objective.params.get("carrier_id", 0)))
	var here := character.current_ship
	if anchor == null or here == null:
		return FAR_KM
	if System.find_for(anchor) != System.find_for(here):
		return FAR_KM  # Another system: far, for now.
	# An intercept is as far as where the contact was seen, not its issuer.
	var target := ThreatAssessment.place_of(System.find_for(here), objective.params) \
			if objective.params.has("position") else anchor.global_position
	return here.global_position.distance_to(target) / 1000.0


## The ship with [param ship_id] in the system named [param system_name], or null.
static func ship_by_id(galaxy: Galaxy, system_name: String, ship_id: int) -> Ship:
	var system := galaxy.zones.get_system(system_name)
	if system == null:
		return null
	for s in system.get_ships():
		if s.ship_id == ship_id and not s.is_queued_for_deletion():
			return s
	return null
