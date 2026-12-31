class_name CommanderReinforce
extends RefCounted
## Server: a commander's help for its side's other systems (NPC hyperspace
## travel, slice 6; owner, 2026-12-16 and 2026-12-22), without nodes of its own
## (PostReinforcements calls this).
##
## For each other system where its side owns a ship, station or gate and
## remembers hostiles (ThreatMemory), it keeps one REINFORCE posting for its
## carrier's air group, sent only when the hostiles outnumber the fighters there
## (shortfall). Slots: as many as they are short, up to doctrine's
## reinforce_fighters, and never a pilot its own patrols still want. When there
## are too few to go round, UtilityScorer says who comes first.
##
## Once posted it stands until the threat is gone, outnumbered or not: turning
## round half way because one hostile left would waste the trip. Then its pilots
## are sent home (HyperspacePatrol.send_home).

## Fighters this close to where a hostile was last seen can answer it, m.
const DEFEND_WITHIN := 20000.0


## Keeps [param issuer_id]'s reinforcement postings from [param anchor] (its
## carrier) at [param now] (seconds), of at most [param most] fighters each;
## 0 sends none and recalls those out. Returns the postings kept.
static func keep_posted(board: ObjectiveBoard, issuer_id: int, anchor: Ship, most: int,
		now: float) -> Array[Objective]:
	var kept: Array[Objective] = []
	var galaxy := Galaxy.find_for(anchor)
	var side := anchor.faction
	var home := System.find_for(anchor)
	if galaxy == null or side == null or home == null:
		return kept
	var postings := _postings_of(board, anchor)  # system name -> Objective
	var spare := spare_pilots(board, anchor).size() if most > 0 else 0
	for o: Objective in postings.values():
		_release_lost(galaxy, o)
		spare -= o.open_slots()
	var wanting: Array[Dictionary] = []
	for title: String in side.system_threats if most > 0 else {}:
		var system := galaxy.zones.get_system(title)
		var posting: Objective = postings.get(title)
		var taken := posting != null and not posting.claims.is_empty()
		if system == null or system == home or not can_reach(galaxy, anchor, system) \
				or not (taken or is_ours(side, system)):
			continue
		var short := mini(shortfall(galaxy, side, system, anchor.ship_id), most)
		if posting == null:
			if short > 0:
				wanting.append({"system": system, "short": short,
						"score": urgency(side, title, short, most, now)})
			continue
		if short <= 0 and not taken:
			continue  # No longer needed, and nobody has taken it: called off below.
		# With nothing left there to defend, those sent stay but no more go.
		var more := mini(short - posting.slots, spare) if is_ours(side, system) else 0
		if more > 0:
			board.set_slots(posting.id, posting.slots + more)
			spare -= more
		postings.erase(title)
		kept.append(posting)
	wanting.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	for want in wanting:
		var slots := mini(want.short, spare)
		if slots <= 0:
			break
		spare -= slots
		kept.append(_post(board, issuer_id, anchor, home, want.system, slots))
	for stale: Objective in postings.values():
		stand_down(galaxy, stale)
	return kept


## Calls [param posting] off: every pilot who took it is sent home.
static func stand_down(galaxy: Galaxy, posting: Objective) -> void:
	for id: int in posting.claims.duplicate():
		HyperspacePatrol.send_home(galaxy, posting, id)
	galaxy.state.objectives.cancel(posting.id)
	Log.log(["Called off: ", posting], Log.MessageType.INFO)


## Whether there is still a hostile to hunt for [param posting], and a gate
## there to hunt by and leave through.
static func is_needed(galaxy: Galaxy, posting: Objective) -> bool:
	var title: String = posting.params.get("system", "")
	var side := galaxy.factions.get_by_id(posting.faction_id)
	var system := galaxy.zones.get_system(title)
	return side != null and system != null and ThreatMemory.gate_of(system) != null \
			and not ThreatMemory.threats_in(side, title).is_empty()


## How badly [param title] needs [param short] fighters of the [param most] that
## may go (0..1): the more they are short, and the fresher the last sighting.
static func urgency(side: Faction, title: String, short: int, most: int, now: float) -> float:
	var threats := ThreatMemory.threats_in(side, title)
	var last := -INF
	for id: int in threats:
		last = maxf(last, threats[id]["seen"])
	return UtilityScorer.score(considerations(), {
		"short": float(short) / maxf(1.0, most),
		"fresh": 1.0 - (now - last) / ThreatMemory.FORGET_SECONDS,
	})


static func considerations() -> Array[UtilityConsideration]:
	var short := UtilityConsideration.new()
	short.input = &"short"
	short.curve = UtilityConsideration.rising(0.2)
	var fresh := UtilityConsideration.new()
	fresh.input = &"fresh"
	fresh.curve = UtilityConsideration.rising(0.2)
	return [short, fresh]


## How many more hostiles [param side] remembers in [param system] than there
## are fighters to meet them: its own there, and those other carriers than
## [param carrier_id] are sending. 0 or less: not outnumbered.
static func shortfall(galaxy: Galaxy, side: Faction, system: System, carrier_id: int) -> int:
	var short := ThreatMemory.threats_in(side, String(system.name)).size()
	var sent := {}  # Pilots on their way or there to help: they are no part of what the system has.
	for o in galaxy.state.objectives.all():
		if o.type == Objective.Type.REINFORCE and o.params.get("system") == String(system.name):
			for id in o.claims:
				sent[id] = true
			if o.params.get("anchor_ship_id") != carrier_id and _same_side(galaxy, o.faction_id, side):
				short -= o.slots
	return short - defenders(side, system, sent)


## The fighters [param side] has near the hostiles it remembers in
## [param system]: those flying, and pilots aboard a carrier there with a
## fighter to launch in. Not the pilots in [param sent] (a set of IDs).
static func defenders(side: Faction, system: System, sent: Dictionary) -> int:
	var gate := ThreatMemory.gate_of(system)
	if gate == null:
		return 0
	var frame := PatrolRoute.anchor_frame(gate)
	var places := ThreatMemory.threats_in(side, String(system.name)).values().map(
			func(t: Dictionary) -> Vector3: return frame * (t["local"] as Vector3))
	var count := 0
	# Untyped: a freed ship can still be listed until its faction lets go.
	for owned in side.top_faction.owned_ships:
		if not is_instance_valid(owned) or not owned is Ship or owned.is_queued_for_deletion() \
				or System.find_for(owned) != system:
			continue
		var ship: Ship = owned
		if not places.any(func(at: Vector3) -> bool:
				return ship.global_position.distance_to(at) <= DEFEND_WITHIN):
			continue
		if ship.is_station or ship.is_capital:
			count += pilots_aboard(ship).filter(func(c: Character) -> bool: return not sent.has(c.pilot_id)).size()
		elif is_armed(ship) and ship.get_crew().any(func(c: Character) -> bool: return not sent.has(c.pilot_id)):
			count += 1
	return count


## The NPC pilots of [param carrier]'s air group aboard it, no more than it has
## fighters for (its cargo shuttles' pilots are in its air group too).
static func pilots_aboard(carrier: Ship) -> Array[Character]:
	return wing_aboard(carrier).slice(0, _fighters_in(carrier))


## The NPC pilots of [param carrier]'s air group aboard it.
static func wing_aboard(carrier: Ship) -> Array[Character]:
	var out: Array[Character] = []
	for c in carrier.get_crew():
		if not c.is_player() and not c.is_queued_for_deletion() and c.on_duty \
				and c.wing_carrier_id == carrier.ship_id:
			out.append(c)
	return out


## The fighters in [param carrier]'s hangars that its NPC pilots may take (none
## assigned to a player); without a hangar it launches new ones.
static func _fighters_in(carrier: Ship) -> int:
	var hangars := ShipStorage.all_of(carrier)
	if hangars.is_empty():
		return 1_000_000
	var fighters := 0
	for hangar in hangars:
		fighters += hangar.stored().filter(func(r: ObjectRecord) -> bool:
				return r.content_id == carrier.launch_ship_id and hangar.ownership_of(r).assigned_pilot_id == 0).size()
	return fighters


## The pilots [param anchor] can send away: aboard, with no orders, past those
## its own patrols still have room for, and no more than the fighters that aren't
## spoken for by those waiting to launch (without one, a pilot takes a shuttle).
## [param may_go] (a pilot -> bool) leaves out the others before the patrols' places are taken off:
## afterwards, a place could be kept for one who wasn't going anyway, and the patrol lose a pilot.
static func spare_pilots(board: ObjectiveBoard, anchor: Ship, may_go := Callable()) -> Array[Character]:
	var idle: Array[Character] = []
	var fighters := _fighters_in(anchor)
	for c in wing_aboard(anchor):
		var orders := board.claimed_by(c.pilot_id) + board.assigned_to(c.pilot_id)
		if orders.is_empty():
			if not may_go.is_valid() or may_go.call(c):
				idle.append(c)
		elif not orders.any(func(o: Objective) -> bool: return o.type == Objective.Type.CARGO_RUN):
			fighters -= 1
	idle = idle.slice(0, maxi(fighters, 0))
	var wanted := 0
	for type in [Objective.Type.PATROL, Objective.Type.HYPERSPACE_PATROL]:
		for o in board.all():
			if o.type == type and o.audience == Objective.Audience.POSTED and not o.is_for_players() \
					and o.params.get("anchor_ship_id") == anchor.ship_id:
				wanted += o.open_slots()
	return idle.slice(wanted)


## Whether [param ship] has guns to fight with.
static func is_armed(ship: Ship) -> bool:
	return GunAim.gun_axis(ship)["speed"] > 0.0


## Whether [param side]'s top faction owns a station, a capital ship or a gate
## in [param system] (owner, 2026-12-16). A fighter passing through doesn't
## make a system theirs to defend.
static func is_ours(side: Faction, system: System) -> bool:
	for owned in side.top_faction.owned_ships:
		if is_instance_valid(owned) and not owned.is_queued_for_deletion() and System.find_for(owned) == system \
				and (not owned is Ship or owned.is_station or owned.is_capital):
			return true
	return false


## Whether [param anchor]'s fighters can get to [param system]: a gate to leave
## by, a beacon there to come out at, and a gate there to come home through.
static func can_reach(galaxy: Galaxy, anchor: Ship, system: System) -> bool:
	return NpcTravel.gate_for(anchor, 0) != null and ThreatMemory.gate_of(system) != null \
			and NpcTravel.can_reach(galaxy, System.find_for(anchor), system)


## [param character]'s claimed REINFORCE order, or null.
static func order_for(character: Character, galaxy: Galaxy) -> Objective:
	if character == null or galaxy == null:
		return null
	var held := CrewOrders.held_claim(character, galaxy)
	return held if held and held.type == Objective.Type.REINFORCE else null


static func _post(board: ObjectiveBoard, issuer_id: int, anchor: Ship, home: System, system: System,
		slots: int) -> Objective:
	var posting := board.post(Objective.Type.REINFORCE, issuer_id, anchor.faction_id, slots, {
		"anchor_ship_id": anchor.ship_id,
		"home": String(home.name),
		"system": String(system.name),
	}, "Reinforce %s: hunt the hostiles there" % system.title())
	Log.log([anchor.name, " posted ", posting, ": ", posting.description], Log.MessageType.INFO)
	return posting


static func _same_side(galaxy: Galaxy, faction_id: int, side: Faction) -> bool:
	var other := galaxy.factions.get_by_id(faction_id)
	return other != null and other.top_faction == side.top_faction


## Pilots of [param posting] no longer in the world (killed, not respawned) let
## go of it, so others can take their place.
static func _release_lost(galaxy: Galaxy, posting: Objective) -> void:
	for id: int in posting.claims.duplicate():
		if galaxy.zones.character_by_pilot_id(id) == null:
			galaxy.state.objectives.release(posting.id, id)


## The REINFORCE postings from [param anchor], by system name. Whoever posted
## them: a new commander takes over the last one's.
static func _postings_of(board: ObjectiveBoard, anchor: Ship) -> Dictionary:
	var out := {}
	for o in board.all():
		if o.type == Objective.Type.REINFORCE and not o.is_closed() and o.params.get("anchor_ship_id") == anchor.ship_id:
			out[o.params.get("system", "")] = o
	return out
