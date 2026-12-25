class_name CommanderRaid
extends RefCounted
## Server: a carrier's commander in hyperspace sending raids at cargo ships on the
## tachyon beam (#74; owner, 2026-12-24), without nodes of its own (the command tree's
## SendRaids calls this once a second). What a raid then does is RaidDuty's.
##
## Cargo ships cruise faster than a fighter can catch up with, so only one still braking
## for a beacon can be raided: the raid must be waiting by the time it comes past. So a
## scout goes out along the beam when the next raid is nearly due, and the raid launches
## when its side sees a cargo ship it can still get ahead of. The scout stays out until the
## raid is over: coming home, it would take the bay the raid launches from.
##
## One raid at a time, and raid_every_seconds (doctrine) from one's start to the next's,
## for all the faction's carriers together, so more carriers don't mean more raids. The
## clock is kept in WorldState.arrivals, by the faction's name, so it is saved.

## Where the raid waits: beside the beam, this far from the beacon the prey is bound for, m.
## They run with it over the next 15 km and need the 15 after that to aim and shoot: from
## 14 km in they keep off the vortex of its gate, and they must have
## room to stop. Almost on the beam: a prey that passes a kilometre off swings by too fast
## to aim at.
const STRIKE := 50_000.0
const STRIKE_ASIDE := 300.0
## Where the scout watches from: this far out from the beacon, or this far short of the
## other end of a short beam; aside of it, out of sight of the ships on it (they see a
## fighter from 5 km), while a braking shuttle is seen from 12.
const SCOUT_OUT := 240_000.0
const SCOUT_SHORT := 30_000.0
const SCOUT_ASIDE := 6000.0
## A carrier further from where its raid would wait than this sends none, m.
const CARRIER_WITHIN := 50_000.0
## The scout leaves this long before a raid may (7 minutes; it needs about 6), and a
## carrier whose scout is shot down waits this long before it tries again (5 minutes).
const SCOUT_AHEAD_TICKS := 25_200
const SCOUT_LOST_TICKS := 18_000
## Time a carrier needs between one fighter and the next, and one to get up to speed and
## stop again on its way, s (measured).
const LAUNCH_SECONDS := 8.0
const START_AND_STOP_SECONDS := 25.0
## A ship on the beam: no further from it than this, m, and going along it at least this fast, m/s.
const ON_BEAM := 3000.0
const UNDER_WAY := 100.0
## How often a commander looks (SendRaids ticks once a second).
const LOOK_TICKS := 60


## [param commander] of [param ship] looks: sends a scout, or a raid. The order posted, or null.
static func think(galaxy: Galaxy, commander: Character, ship: Ship) -> Objective:
	var side := ship.faction
	var doctrine := side.get_doctrine() if side else null
	if doctrine == null or doctrine.raid_fighters <= 0 or System.find_for(ship) != galaxy.zones.hyperspace():
		return null
	var now := NetworkTime.tick
	var clock := clock_of(galaxy, side, doctrine)
	var raid := order_of(galaxy, side, Objective.Type.RAID)
	if raid:
		if raid.params.anchor_ship_id == ship.ship_id or RaidDuty.home_of(galaxy, raid) == null:
			_look_after(galaxy, raid)
		return null
	var scout := order_of(galaxy, side, Objective.Type.SCOUT)
	if scout:
		# Another carrier's turn, once that scout is home.
		var home := RaidDuty.home_of(galaxy, scout)
		if home == null or scout.params.has("ended"):
			RaidDuty.finish(galaxy, scout)
		elif home != ship and not _can_raid(galaxy, side, home):
			RaidDuty.finish(galaxy, scout, "carrier can't raid")
		if scout.is_closed():
			scout = null
	if now < clock.next_tick - SCOUT_AHEAD_TICKS:
		if scout and scout.params.anchor_ship_id == ship.ship_id:
			RaidDuty.finish(galaxy, scout, "watch is over")  # After the raid it was out for.
		return null
	if scout and scout.params.has("ended"):
		return null  # On its way home.
	# The one whose scout is out, else the first that can: the others leave it to them.
	if (scout.params.anchor_ship_id if scout else _first_carrier(galaxy, side)) != ship.ship_id:
		return null
	var route := route_for(galaxy, ship)
	if route.is_empty():
		return null
	var free := free_pilots(galaxy, ship)
	if now >= clock.next_tick and free.size() >= doctrine.raid_fighters:
		var prey := choose_prey(galaxy, ship, route, doctrine.raid_fighters)
		if prey:
			raid = _post_raid(galaxy, commander.pilot_id, ship, route, prey, free.slice(0, doctrine.raid_fighters))
			if raid:
				clock.next_tick = now + _ticks(doctrine.raid_every_seconds)
				clock.made += 1
				return raid
	# One pilot stays for the scout only while the raid still has enough without.
	if scout == null and free.size() > doctrine.raid_fighters:
		return _post_scout(galaxy, commander.pilot_id, ship, route, free.back())
	return null


## When [param side] may raid next, and how often it has: a new one starts a whole
## interval from now, as the arrivals' do.
static func clock_of(galaxy: Galaxy, side: Faction, doctrine: FactionDoctrine) -> ArrivalClock:
	var clocks := galaxy.state.arrivals
	var title := "Raids: " + side.resource_name
	if not clocks.has(title):
		clocks[title] = ArrivalClock.new(NetworkTime.tick + _ticks(doctrine.raid_every_seconds))
	return clocks[title]


## [param side]'s order of [param type] still open, of any of its carriers, or null.
static func order_of(galaxy: Galaxy, side: Faction, type: Objective.Type) -> Objective:
	for o in galaxy.state.objectives.all():
		if o.type == type and o.faction_id == side.faction_id and not o.is_closed():
			return o
	return null


## Whether [param character] is out as a scout.
static func is_scouting(character: Character, galaxy: Galaxy) -> bool:
	var held := CrewOrders.held_claim(character, galaxy)
	return held != null and held.type == Objective.Type.SCOUT


# Where -------------------------------------------------------------------------

## Where [param carrier]'s raids go: {"beacon": the nearer end of the beam it is beside,
## "out": the way along the beam from there, "strike", "scout": where the raid and the
## scout wait}. Empty with no beam, or too far off to raid from.
static func route_for(galaxy: Galaxy, carrier: Ship) -> Dictionary:
	var hyperspace := galaxy.zones.hyperspace()
	var at := carrier.global_position
	var best := {}
	var nearest := CARRIER_WITHIN
	for beam in hyperspace.beams.list() if hyperspace and hyperspace.beams else ([] as Array[Array]):
		if not is_instance_valid(beam[0]) or not is_instance_valid(beam[1]):
			continue
		for end in 2:
			var beacon: Vector3 = beam[end].global_position
			var length := beacon.distance_to(beam[1 - end].global_position)
			var scout_out := minf(SCOUT_OUT, length - SCOUT_SHORT)
			if scout_out <= STRIKE:
				continue
			var out: Vector3 = (beam[1 - end].global_position - beacon) / length
			var strike := beacon + out * STRIKE
			if strike.distance_to(at) >= nearest:
				continue
			nearest = strike.distance_to(at)
			# On the carrier's side of the beam.
			var aside := at - beacon
			aside = (aside - out * aside.dot(out)).normalized()
			if aside == Vector3.ZERO:
				aside = out.cross(Vector3.RIGHT if absf(out.y) > 0.9 else Vector3.UP).normalized()
			best = {"beacon": beacon, "out": out, "strike": strike + aside * STRIKE_ASIDE,
					"scout": beacon + out * scout_out + aside * SCOUT_ASIDE}
	return best


## The carrier whose turn it is: the first (lowest ID) an NPC commands, near enough to a
## beacon and with pilots enough. 0 with none.
static func _first_carrier(galaxy: Galaxy, side: Faction) -> int:
	var first := 0
	for ship in galaxy.zones.hyperspace().get_ships():
		if (first == 0 or ship.ship_id < first) and _can_raid(galaxy, side, ship):
			first = ship.ship_id
	return first


static func _can_raid(galaxy: Galaxy, side: Faction, ship: Ship) -> bool:
	return ship.faction == side and ship.is_capital and not ship.is_queued_for_deletion() and _npc_commands(ship) \
			and free_pilots(galaxy, ship).size() >= side.get_doctrine().raid_fighters \
			and not route_for(galaxy, ship).is_empty()


static func _npc_commands(ship: Ship) -> bool:
	return ship.get_crew().any(func(c: Character) -> bool:
			return not c.is_player() and not c.is_queued_for_deletion() and c.current_console != null \
					and c.current_console.get_capability(CommandCapability) != null)


## [param carrier]'s NPC pilots aboard it with nothing to do, each with a fighter to take.
static func free_pilots(galaxy: Galaxy, carrier: Ship) -> Array[Character]:
	var out: Array[Character] = []
	for pilot in CommanderReinforce.spare_pilots(galaxy.state.objectives, carrier):
		if pilot.current_ship == carrier:
			out.append(pilot)
	return out


# Whom --------------------------------------------------------------------------

## The ships in the picture [param side] shares now (FogOfWar.pictures_of: never what a
## covert ship alone sees). Untyped inside: a freed ship can be listed until the next scan.
static func seen_by(side: Faction) -> Array[Ship]:
	var out: Array[Ship] = []
	for seen in FogOfWar.pictures_of(side.top_faction)["shared"] if side else {}:
		if is_instance_valid(seen) and seen is Ship and not seen.is_queued_for_deletion() and seen.faction != null:
			out.append(seen)
	return out


static func is_in_hyperspace(galaxy: Galaxy, ship_id: int) -> bool:
	return CrewOrders.ship_by_id(galaxy, galaxy.zones.hyperspace().name, ship_id) != null


## The cargo ship [param carrier]'s raid of [param fighters] goes for: hostile, seen by its
## side, on its way along the beam to [param route]'s beacon, and far enough out that the
## raid is there first. Of those, the one that comes first. Null with none.
static func choose_prey(galaxy: Galaxy, carrier: Ship, route: Dictionary, fighters: int) -> Ship:
	var needed := seconds_to_wait(carrier, route, fighters)
	var best: Ship = null
	var soonest := INF
	for ship in seen_by(carrier.faction):
		if not RaidDuty.is_cargo_ship(ship) or System.find_for(ship) != System.find_for(carrier) \
				or not Hostility.hostile(carrier.faction, ship.faction_to(carrier.faction)):
			continue
		var left := seconds_left(ship.global_position, ship.linear_velocity, route)
		if left >= needed and left < soonest:
			best = ship
			soonest = left
	return best


## How long until a ship at [param at] going at [param velocity] is where [param route]'s
## raid waits, s, braking evenly to stop at the beacon, as pilots plan it (within a tenth of
## measured flights). -1 when it isn't on its way there along the beam.
static func seconds_left(at: Vector3, velocity: Vector3, route: Dictionary) -> float:
	var from_beacon: Vector3 = at - route.beacon
	var along := from_beacon.dot(route.out)
	var speed := -velocity.dot(route.out)
	if along < STRIKE or speed < UNDER_WAY or (from_beacon - route.out * along).length() > ON_BEAM:
		return -1.0
	return 2.0 * along / speed * (1.0 - sqrt(STRIKE / along))


## How long until [param fighters] of [param carrier]'s have launched and got to where they
## wait, s. The last may meet the prey on its way there.
static func seconds_to_wait(carrier: Ship, route: Dictionary, fighters: int) -> float:
	return LAUNCH_SECONDS * (fighters - 1) + START_AND_STOP_SECONDS + carrier.global_position.distance_to(route.strike) / AiPilot.CRUISE_SPEED


# Orders ------------------------------------------------------------------------

static func _post_raid(galaxy: Galaxy, issuer_id: int, carrier: Ship, route: Dictionary, prey: Ship,
		pilots: Array[Character]) -> Objective:
	var order := _give(galaxy, Objective.Type.RAID, issuer_id, carrier, pilots, {
		"prey_id": prey.ship_id,
		"beacon": route.beacon,
		"out": route.out,
		"position": route.strike,
		"places": pilots.map(func(c: Character) -> int: return c.pilot_id),
		"sent": pilots.size(),
		"since": NetworkTime.tick,
		"seen": NetworkTime.tick,
		"seen_at": prey.global_position,
		"seen_speed": -prey.linear_velocity.dot(route.out),
	}, "Raid " + prey.name)
	if order:
		Log.log([carrier.name, " sends ", order.claims.size(), " to raid ", prey.name], Log.MessageType.INFO)
	return order


static func _post_scout(galaxy: Galaxy, issuer_id: int, carrier: Ship, route: Dictionary,
		pilot: Character) -> Objective:
	var order := _give(galaxy, Objective.Type.SCOUT, issuer_id, carrier, [pilot] as Array[Character],
			{"beacon": route.beacon, "out": route.out, "position": route.scout}, "Watch the beam for cargo ships")
	if order:
		Log.log([carrier.name, " sends ", pilot.name, " to watch the beam"], Log.MessageType.INFO)
	return order


## A posting that [param pilots] claim at once, or null when none could.
static func _give(galaxy: Galaxy, type: Objective.Type, issuer_id: int, carrier: Ship, pilots: Array[Character],
		params: Dictionary, description: String) -> Objective:
	var board := galaxy.state.objectives
	params.merge({"anchor_ship_id": carrier.ship_id, "system": String(System.find_for(carrier).name)})
	var order := board.post(type, issuer_id, carrier.faction_id, pilots.size(), params, description)
	for pilot in pilots:
		var why := board.claim(order.id, pilot.pilot_id, pilot.faction, galaxy.factions, pilot.wing_carrier_id)
		if why:
			Log.log([pilot.name, " could not claim ", order, ": ", why], Log.MessageType.WARNING)
	if order.claims.is_empty():
		board.cancel(order.id)
		return null
	board.set_slots(order.id, order.claims.size())
	return order


## The commander, each look: notes when the prey was last seen, and ends an order whose
## pilots are all still aboard (in flight their own tree does).
static func _look_after(galaxy: Galaxy, raid: Objective) -> void:
	RaidDuty.note_seen(galaxy, raid)
	if RaidDuty.is_over(galaxy, raid):
		RaidDuty.finish(galaxy, raid)


## The scout on [param order] was shot down: no other for a while, or they would go one
## after another into whoever waits there.
static func scout_lost(galaxy: Galaxy, order: Objective) -> void:
	var side := galaxy.factions.get_by_id(order.faction_id)
	var doctrine := side.get_doctrine() if side else null
	if doctrine:
		var clock := clock_of(galaxy, side, doctrine)
		clock.next_tick = maxi(clock.next_tick, NetworkTime.tick + SCOUT_LOST_TICKS + SCOUT_AHEAD_TICKS)


static func _ticks(seconds: float) -> int:
	return maxi(1, roundi(seconds / NetworkTime.ticktime))
