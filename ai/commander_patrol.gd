class_name CommanderPatrol
extends RefCounted
## Server: a commander's patrol, without nodes of its own (the commander tree's
## tasks call these). From the threat to its ship, doctrine says how many
## fighters it wants out (wanted_fighters); it keeps one patrol posting with
## that many slots (keep_patrol_posted), counting only the pilots who accepted
## it. fighters_out lists its side's fighters near it, for whoever needs them.
##
## When fewer are wanted than have accepted, it recalls the surplus: their
## claims released, each assigned a DOCK order home (NPCs before players), and
## the posting shrunk to what is wanted.
##
## Beside it stands a second patrol that only players may take
## (keep_player_patrol_posted): NPCs fill the first within a second.

## Places on the players' patrol: more than a server holds players (network.gd MAX_PEERS),
## so it is never full.
const PLAYER_SLOTS := 16


## How many fighters [param doctrine] wants out at [param threat].
static func wanted_fighters(doctrine: FactionDoctrine, threat: float) -> int:
	if doctrine == null:
		return 0
	return doctrine.minimum_patrol_fighters + ceili(threat * doctrine.fighters_per_threat)


## The fighters on [param anchor]'s side (its faction or a wing below it) out in
## its system within [param radius] metres of it: crewed ships that are
## neither stations nor capital ships.
static func fighters_out(anchor: Ship, radius: float) -> Array[Ship]:
	var out: Array[Ship] = []
	var system := System.find_for(anchor)
	var side := anchor.faction
	if system == null or side == null:
		return out
	for ship in system.get_ships():
		if ship == anchor or ship.is_queued_for_deletion() or ship.is_station or ship.is_capital:
			continue
		var f := ship.faction
		if f == null or not (f == side or f.is_a_parent(side)):
			continue
		if ship.global_position.distance_to(anchor.global_position) > radius:
			continue
		if _crew_ids(ship).is_empty():
			continue
		out.append(ship)
	return out


## Keeps one patrol posting by [param issuer_id] round [param anchor] with
## slots for [param wanted] fighters. Only pilots who accepted it count: a
## fighter out without a claim (a player flying nearby) displaces nobody
## (owner, 2026-11-29). Posts it when it is needed and there is none; adds
## slots when more are wanted; when fewer, recalls the surplus. Returns the
## posting, or null when none is needed or posted.
static func keep_patrol_posted(board: ObjectiveBoard, issuer_id: int, anchor: Ship, wanted: int,
		radius: float) -> Objective:
	var posting := posting_of(board, issuer_id, anchor)
	if posting == null:
		if wanted <= 0:
			return null
		var system := System.find_for(anchor)
		posting = board.post(Objective.Type.PATROL, issuer_id, anchor.faction_id, wanted, {
			"route": PatrolRoute.pick(anchor, radius),
			"anchor_ship_id": anchor.ship_id,
			"system": String(system.name) if system else "",
		}, "Patrol within %d km of %s" % [roundi(radius / 1000.0), anchor.name])
		Log.log([anchor.name, " posted ", posting, ": ", posting.description], Log.MessageType.INFO)
		return posting
	if wanted > posting.slots:
		board.set_slots(posting.id, wanted)
		Log.log([anchor.name, " wants more on patrol: ", posting], Log.MessageType.INFO)
	elif wanted <= 0:
		recall(board, issuer_id, anchor, posting, posting.claims.size())
		board.cancel(posting.id)  # None wanted: no patrol.
		Log.log([anchor.name, " stands its patrol down"], Log.MessageType.INFO)
		return null
	elif wanted < posting.slots:
		if posting.claims.size() > wanted:
			recall(board, issuer_id, anchor, posting, posting.claims.size() - wanted)
		board.set_slots(posting.id, wanted)
	return posting


## Sends [param count] of [param posting]'s claimants home: NPCs before players,
## and pilots no longer in the world (their claims just go) before either.
static func recall(board: ObjectiveBoard, issuer_id: int, anchor: Ship, posting: Objective,
		count: int) -> void:
	var galaxy := Galaxy.find_for(anchor)
	var system := System.find_for(anchor)
	var order := posting.claims.duplicate()
	var rank := func(id: int) -> int:
		var c := galaxy.zones.character_by_pilot_id(id) if galaxy else null
		return 0 if c == null else (2 if c.is_player() else 1)
	order.sort_custom(func(a: int, b: int) -> bool: return rank.call(a) < rank.call(b))
	for id: int in order.slice(0, mini(count, order.size())):
		board.release(posting.id, id)
		if rank.call(id) == 0:
			continue  # Not in the world: nobody to send home.
		var dock := board.assign(Objective.Type.DOCK, issuer_id, id, anchor.faction_id, {
			"carrier_id": anchor.ship_id,
			"system": String(system.name) if system else "",
		}, "Return to %s" % anchor.name)
		Log.log([anchor.name, " recalls pilot ", id, ": ", dock], Log.MessageType.INFO)


## Keeps a patrol round [param anchor] that players can always take and NPCs never
## do (owner, 2026-12-27), apart from the NPCs' own: nobody is recalled from it, and
## what the commander wants out doesn't change it. Issued by the world (0), so it
## outlives its commander. Posted anew if [param anchor] changed sides or systems.
static func keep_player_patrol_posted(board: ObjectiveBoard, anchor: Ship, radius: float) -> Objective:
	var system := System.find_for(anchor)
	var system_name := String(system.name) if system else ""
	var posting := player_posting_of(board, anchor)
	if posting and (posting.faction_id != anchor.faction_id or posting.params.get("system") != system_name):
		board.cancel(posting.id)
		posting = null
	if posting == null:
		posting = board.post(Objective.Type.PATROL, 0, anchor.faction_id, PLAYER_SLOTS, {
			"route": PatrolRoute.pick(anchor, radius),
			"anchor_ship_id": anchor.ship_id,
			"system": system_name,
			"players_only": true,
		}, "Patrol within %d km of %s" % [roundi(radius / 1000.0), anchor.name])
		Log.log([anchor.name, " posted ", posting, " for players: ", posting.description], Log.MessageType.INFO)
	var galaxy := Galaxy.find_for(anchor)
	for id: int in posting.claims.duplicate():
		if galaxy and galaxy.zones.character_by_pilot_id(id) == null:
			board.release(posting.id, id)  # Gone for good: who respawns keeps their pilot ID.
	return posting


## [param ship] was destroyed (SpawnService): the players' patrol round it goes too, as
## no commander is left to do it.
static func lost(galaxy: Galaxy, ship: Ship) -> void:
	for posting in [player_posting_of(galaxy.state.objectives, ship),
			HyperspacePatrol.player_posting_of(galaxy.state.objectives, ship)]:
		if posting:
			galaxy.state.objectives.cancel(posting.id)


## The patrol round [param anchor] for players only, or null.
static func player_posting_of(board: ObjectiveBoard, anchor: Ship) -> Objective:
	for o in board.all():
		if o.type == Objective.Type.PATROL and o.is_for_players() \
				and o.params.get("anchor_ship_id") == anchor.ship_id:
			return o
	return null


## The open or filled patrol [param issuer_id] posted round [param anchor] for its
## NPCs (and any player who is quicker).
static func posting_of(board: ObjectiveBoard, issuer_id: int, anchor: Ship) -> Objective:
	for o in board.issued_by(issuer_id):
		if o.type == Objective.Type.PATROL and o.audience == Objective.Audience.POSTED \
				and not o.is_for_players() and o.params.get("anchor_ship_id") == anchor.ship_id:
			return o
	return null


static func _crew_ids(ship: Ship) -> Array[int]:
	var ids: Array[int] = []
	for c in ship.get_crew():
		if not c.is_queued_for_deletion():
			ids.append(c.pilot_id)
	return ids
