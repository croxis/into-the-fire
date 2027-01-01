class_name HyperspacePatrol
extends RefCounted
## Server: a commander's patrol in hyperspace (NPC hyperspace travel, slice 5;
## owner, 2026-12-14 and 2026-12-16), without nodes of its own: the command
## tree's PostHyperspacePatrol and the pilot's hyperspace_patrol tree
## (ai/trees/hyperspace_patrol.tres, ai/tasks/hyperspace_patrol/) call these.
##
## The commander keeps one HYPERSPACE_PATROL posting round its carrier with
## doctrine's hyperspace_patrol slots (keep_posted). Its air group's pilots
## claim it and launch as for a patrol; at the helm they leave by their
## system's gate (the travel tree's tasks), then fly the circuit: out along each
## tachyon beam from their beacon and back. They turn TURN out from the beacon,
## not at it: a ship coming back within 10 km of it (BeaconRoute) would open the
## home gate each time. Done, they are sent home (send_home): the claim let go,
## a TRAVEL order home (out by the exit) and a DOCK order on the carrier, so the
## travel tree and then the dock take over, and the slot is open for the next
## launch.
##
## Players of a faction that has a rank for it (MeritRules.hyperspace_patrol_rank; owner,
## 2026-12-28) have their own posting round each base of it, for that rank and up, that NPCs never take
## (keep_player_patrol_posted): one circuit, counted and paid by PatrolShifts, flown by hand.
## The commander's posting there is then not offered to players.

## How far out along each beam a patrol flies from its beacon, m.
const OUT := 50000.0
## Where it turns between beams, m from its beacon: outside BeaconRoute's 10 km.
const TURN := 20000.0
## How far short of the far beacon's arrival range it stops on a short beam, m.
const SPARE := 5000.0
## Within this of a leg's point, the leg is flown, m. Braking eases in toward
## the point, so it is slow here, and the next leg turns it about anyway.
const LEG_REACHED := 1000.0


## The points a patrol from [param home] (a system's name) flies to in turn, in
## hyperspace: per beam from home's beacon, the turn TURN out along it, OUT out
## (on a short beam, SPARE short of the far beacon's arrival range), the turn
## again. [param side]'s own patrol flies all of a beam that is its border with one it attacks
## there (Hostility.BORDER), so that two sides' patrols meet. Empty when home has no beacon or its beacon no beam.
static func circuit(galaxy: Galaxy, home: String, side: Faction = null) -> Array[Vector3]:
	var legs: Array[Vector3] = []
	var route := NpcTravel.beacon_route(galaxy, home)
	var hyperspace := galaxy.zones.hyperspace() if galaxy else null
	if route == null or hyperspace == null or hyperspace.beams == null:
		return legs
	var beacon := route.object
	var from := beacon.global_position
	for beam in hyperspace.beams.list():
		if not (is_instance_valid(beam[0]) and is_instance_valid(beam[1])) or not beacon in beam:
			continue
		var other: SpaceObject = beam[1] if beam[0] == beacon else beam[0]
		var to := other.global_position - from
		var reach := to.length() - route.arrival_range - SPARE
		if not _is_disputed(route.system, Borders.system_at(other), side):
			reach = minf(reach, OUT)
		if reach <= TURN:
			continue  # Too short a beam to go out along and turn on.
		var way := to.normalized()
		legs.append_array([from + way * TURN, from + way * reach, from + way * TURN])
	return legs


## Whether [param side] holds [param near] and skirmishes with whoever holds [param far].
static func _is_disputed(near: System, far: System, side: Faction) -> bool:
	if side == null or far == null or not Borders.controls(near, side):
		return false
	var registry: FactionRegistry = side.registry.get_ref()
	var theirs := registry.get_by_id(far.claimed_by_id)
	return theirs != null and theirs.top_faction != side.top_faction and Hostility.score(side, theirs) <= Hostility.BORDER


## The leg to fly after leg [param index] of [param legs] at [param at]: the
## next once within LEG_REACHED of it; legs.size() when the last is flown.
static func leg_after(index: int, at: Vector3, legs: Array[Vector3]) -> int:
	if index < legs.size() and at.distance_to(legs[index]) <= LEG_REACHED:
		return index + 1
	return index


## [param character]'s claimed hyperspace patrol, or null. (Claimed aboard its
## carrier, as any posting, before it launched: CrewOrders.)
static func order_for(character: Character, galaxy: Galaxy) -> Objective:
	if character == null or galaxy == null:
		return null
	for o in galaxy.state.objectives.claimed_by(character.pilot_id):
		if o.type == Objective.Type.HYPERSPACE_PATROL:
			return o
	return null


## Keeps one hyperspace patrol posting by [param issuer_id] round
## [param anchor] (its carrier) with [param wanted] slots, if its system has a
## circuit; none wanted, it is stood down and its pilots are sent home. Returns
## the posting, or null.
static func keep_posted(board: ObjectiveBoard, issuer_id: int, anchor: Ship, wanted: int) -> Objective:
	var posting := posting_of(board, issuer_id, anchor)
	var galaxy := Galaxy.find_for(anchor)
	var system := System.find_for(anchor)
	if posting == null:
		if wanted <= 0 or galaxy == null or system == null or circuit(galaxy, String(system.name), anchor.faction).is_empty():
			return null
		var params := {"anchor_ship_id": anchor.ship_id, "system": String(system.name)}
		if _player_rank(anchor):
			params["npcs_only"] = true
		posting = board.post(Objective.Type.HYPERSPACE_PATROL, issuer_id, anchor.faction_id, wanted, params,
				"Patrol hyperspace round %s's beacon" % _title(system))
		Log.log([anchor.name, " posted ", posting, ": ", posting.description], Log.MessageType.INFO)
		return posting
	if _player_rank(anchor):
		posting.params["npcs_only"] = true  # One from an older save too.
	if wanted <= 0:
		for id: int in posting.claims.duplicate():
			if galaxy:
				send_home(galaxy, posting, id)
			else:
				board.release(posting.id, id)
		board.cancel(posting.id)
		Log.log([anchor.name, " stands its hyperspace patrol down"], Log.MessageType.INFO)
		return null
	if wanted != posting.slots:
		# Never below those who took it: the surplus finish their circuit, are
		# sent home, and their slots are not filled again.
		board.set_slots(posting.id, wanted)
	return posting


## Keeps the players' hyperspace patrol round [param anchor] posted, where its faction
## has a rank for it, its system has a circuit and it is [param by_gate] (CommanderPatrol.by_gate);
## null otherwise. Issued by the world (0), as the
## players' patrol is (CommanderPatrol), and posted anew if the anchor changed sides or systems.
static func keep_player_patrol_posted(board: ObjectiveBoard, anchor: Ship, by_gate := true) -> Objective:
	var galaxy := Galaxy.find_for(anchor)
	var system := System.find_for(anchor)
	var rank := _player_rank(anchor) if by_gate else ""  # None: no posting.
	var posting := player_posting_of(board, anchor)
	if posting and (rank.is_empty() or posting.faction_id != anchor.faction_id or system == null
			or posting.params.get("system") != String(system.name)):
		board.cancel(posting.id)
		posting = null
	if posting == null:
		if rank.is_empty() or galaxy == null or system == null or circuit(galaxy, String(system.name), anchor.faction).is_empty():
			return null
		posting = board.post(Objective.Type.HYPERSPACE_PATROL, 0, anchor.faction_id, CommanderPatrol.PLAYER_SLOTS, {
			"anchor_ship_id": anchor.ship_id,
			"system": String(system.name),
			"players_only": true,
			"min_rank": rank,
		}, "Patrol hyperspace: out by %s's gate, fly the marks" % _title(system))
		Log.log([anchor.name, " posted ", posting, " for players: ", posting.description], Log.MessageType.INFO)
	for id: int in posting.claims.duplicate():
		if galaxy and galaxy.zones.character_by_pilot_id(id) == null:
			board.release(posting.id, id)
	return posting


## The hyperspace patrol round [param anchor] for players only, or null.
static func player_posting_of(board: ObjectiveBoard, anchor: Ship) -> Objective:
	for o in board.all():
		if o.type == Objective.Type.HYPERSPACE_PATROL and o.is_for_players() and not o.is_closed() \
				and o.params.get("anchor_ship_id") == anchor.ship_id:
			return o
	return null


## The rank a player needs for the hyperspace patrol of [param anchor]'s faction; "": it has none.
static func _player_rank(anchor: Ship) -> String:
	var rules := anchor.faction.merit_rules if anchor.faction else null
	return rules.hyperspace_patrol_rank if rules else ""


static func _title(system: System) -> String:
	return system.display_name if system.display_name else String(system.name)


## Sends pilot [param pilot_id] of [param posting] (a hyperspace patrol, or a
## REINFORCE, whose "home" isn't its "system") home: lets go of its claim
## (the slot opens for the next launch), and, if it is out in a fighter, gives
## it TRAVEL to the posting's system (out of hyperspace by the exit) and DOCK on
## its carrier, which the pilot tree takes in that order. Still aboard a
## carrier (claimed, not launched), it only lets go: orders left assigned there
## would pull it home the next time it launched.
static func send_home(galaxy: Galaxy, posting: Objective, pilot_id: int) -> void:
	var board := galaxy.state.objectives
	board.release(posting.id, pilot_id)
	var character := galaxy.zones.character_by_pilot_id(pilot_id)
	var ship := character.current_ship if character else null
	if ship == null or ship.is_station or ship.is_capital:
		return  # Not in the world, or not out flying: nobody to send.
	var home: String = posting.params.get("home", posting.params.get("system", ""))
	var carrier_id: int = posting.params.get("anchor_ship_id", 0)
	if not character.is_player() or character.ai_flies:  # Only the NPC trees carry a TRAVEL out.
		board.assign(Objective.Type.TRAVEL, posting.issuer_id, pilot_id, posting.faction_id,
				{"destination": home}, "Return to " + home)
	board.assign(Objective.Type.DOCK, posting.issuer_id, pilot_id, posting.faction_id,
			{"carrier_id": carrier_id, "system": home}, "Return to your carrier")
	Log.log(["Pilot ", pilot_id, " heads home from ", posting], Log.MessageType.INFO)


## The open or filled hyperspace patrol [param issuer_id] posted round [param anchor].
static func posting_of(board: ObjectiveBoard, issuer_id: int, anchor: Ship) -> Objective:
	for o in board.issued_by(issuer_id):
		if o.type == Objective.Type.HYPERSPACE_PATROL and o.audience == Objective.Audience.POSTED \
				and o.params.get("anchor_ship_id") == anchor.ship_id:
			return o
	return null
