class_name CommanderProwl
extends RefCounted
## Server: where the NPC commander of a carrier that raids (doctrine's raid_fighters) keeps
## it in hyperspace (owner, 2026-12-25), without nodes of its own. This holds the rules; which
## applies is decided by the tree ai/trees/prowl.tres, once a second, before the raids' (CommanderRaid).
##
## It waits beside a beam at a raiding place (CommanderRaid.routes: STRIKE from a beacon,
## where raids wait too), with a scout out. With no cargo ship seen coming to that beacon for
## QUIET_TICKS, or with a hostile station or, as far as it knows, warship by the gate there (CommanderRaid.gate_is_guarded),
## it goes to another: where its side last saw one, else the one it has not been
## to for longest. From a stronger force it hides: everyone called home, it slides out to the
## edge of the beam's signal, where its own sensor still reads the beam (Sensor.tachyon_sensitive)
## and nobody else's does, until nothing strong has been seen for HIDE_TICKS.
##
## Its orders are one standing HOLD_STATION objective for whoever has the helm, so a player
## there sees it and an NPC flies it (KeepOffBeacons). All it must remember about the carrier
## is in that order's params, so it is saved: "spot" (the place's key, "" for none), "position",
## "quiet_since" (tick it arrived or a cargo ship was last seen coming, to within SEEN_STEP;
## 0 while on its way), "hiding", "alarm" (tick a stronger force was last seen).
## Where cargo ships were seen is the faction's (Faction.cargo_seen, not saved).

## How far off the beam it waits, m: ships following the beam see it from 3 km (as
## ScenarioArrival.beam_distance).
const ASIDE := 3300.0
## Hiding, this much inside the furthest its sensor reads the beam, m: currents push it about.
const EDGE_MARGIN := 100.0
## No cargo ship seen for this long (45 minutes; owner, 2026-12-25): it goes elsewhere. Gaps of
## 37 minutes are common in the Sandbox, and at 20 it left before the next shuttle came.
const QUIET_TICKS := 162_000
## The order is changed for a cargo ship seen this much later than the last (a minute): each
## change goes to a player at the helm, and one stays in sight for minutes.
const SEEN_STEP := 3600
## Nothing strong seen for this long (10 minutes): it comes out again.
const HIDE_TICKS := 36_000
## Enemies further off than this don't make it hide, m, but for a warship this near the
## beam it waits beside, however far along: its scout sees that one come.
const DANGER := 50_000.0
const ON_ITS_BEAM := 20_000.0
## This near its place it has arrived, m; further off nobody launches.
const THERE := 5000.0


## Gives whoever has [param carrier]'s helm its standing order, if they have none: to the nearest
## free place, or what the last at the helm was told. Null when there is nobody at the helm, or no raiding place.
static func give_order(galaxy: Galaxy, commander: Character, carrier: Ship) -> Objective:
	var helm := _helmsman(carrier)
	var routes := CommanderRaid.routes(galaxy)
	if helm == null or routes.is_empty():
		return null
	var order := order_of(galaxy, carrier)
	if order == null:
		return _go_to(galaxy, commander, carrier, _nearest(galaxy, carrier, CommanderRaid.routes_for(galaxy, carrier.faction)))
	if order.assignee_id != helm.pilot_id:
		var params := order.params
		var text := order.description
		var board := galaxy.state.objectives
		board.cancel(order.id)
		return board.assign(Objective.Type.HOLD_STATION, commander.pilot_id, helm.pilot_id, carrier.faction_id, params, text)
	return order


## [param carrier] was destroyed (SpawnService): its order goes too.
static func lost(galaxy: Galaxy, carrier: Ship) -> void:
	var order := order_of(galaxy, carrier)
	if order:
		galaxy.state.objectives.cancel(order.id)


## [param carrier]'s standing order (HOLD_STATION), or null.
static func order_of(galaxy: Galaxy, carrier: Ship) -> Objective:
	for o in galaxy.state.objectives.all():
		if o.type == Objective.Type.HOLD_STATION and o.params.anchor_ship_id == carrier.ship_id and not o.is_closed():
			return o
	return null


## Where [param pilot] was told to keep its ship, or Vector3.INF.
static func station_for(galaxy: Galaxy, pilot: Character) -> Vector3:
	for o in galaxy.state.objectives.assigned_to(pilot.pilot_id):
		if o.type == Objective.Type.HOLD_STATION and pilot.current_ship \
				and o.params.anchor_ship_id == pilot.current_ship.ship_id:
			return o.params.position
	return Vector3.INF


## Whether scouts and raids may leave [param carrier]: not while it hides or is on its way.
## One without such an order (a player at the helm since before it) may.
static func may_launch(galaxy: Galaxy, carrier: Ship) -> bool:
	var order := order_of(galaxy, carrier)
	return order == null or (not order.params.hiding and _is_there(carrier, order))


# Danger ------------------------------------------------------------------------

## Whether [param carrier]'s side sees a stronger force within DANGER of it: an armed
## capital ship (or one along the beam of [param route], where it waits: place_of), or more armed
## small craft than it has fighters with pilots.
static func in_danger(galaxy: Galaxy, carrier: Ship, route := {}) -> bool:
	var fighters := 0
	for seen in CommanderRaid.seen_by(carrier.faction):
		if seen.is_station or System.find_for(seen) != System.find_for(carrier) \
				or not Hostility.attacks(seen.faction_to(carrier.faction), carrier.faction, seen) \
				or not CargoAlarm.is_armed(seen):
			continue
		var at := seen.global_position
		var near := at.distance_to(carrier.global_position) <= DANGER
		if seen.is_capital and (near or (route and at.distance_to(
				Geometry3D.get_closest_point_to_segment(at, route.beacon, route.far)) <= ON_ITS_BEAM)):
			return true
		if near and not seen.is_capital:
			fighters += 1
	return fighters > 0 and fighters > _with_pilots(galaxy, carrier)


## [param carrier]'s fighters with pilots: aboard and free, out as scout or raiders,
## or coming in to dock.
static func _with_pilots(galaxy: Galaxy, carrier: Ship) -> int:
	var out := CommanderRaid.free_pilots(galaxy, carrier).size()
	for o in galaxy.state.objectives.all():
		if o.type in [Objective.Type.RAID, Objective.Type.SCOUT] and o.params.anchor_ship_id == carrier.ship_id:
			out += o.claims.size()
		elif o.type == Objective.Type.DOCK and o.params.get("carrier_id", 0) == carrier.ship_id \
				and galaxy.state.air_groups.carrier_of(o.assignee_id) == carrier.ship_id:
			out += 1
	return out


## [param carrier] hides, everyone called home; already hiding, only when it last saw the danger changes.
static func hide(galaxy: Galaxy, commander: Character, carrier: Ship) -> void:
	var was := order_of(galaxy, carrier)
	if was.params.hiding:
		galaxy.state.objectives.set_params(was.id, {"alarm": NetworkTime.tick})
		return
	_call_home(galaxy, carrier, "carrier hides")
	var middle := galaxy.zones.hyperspace().beams.nearest_point(carrier.global_position)
	var aside := carrier.global_position - middle
	aside = aside.normalized() if aside.length() > 1.0 else Vector3.UP
	var reach := TachyonBeams.REACH_M * sqrt(carrier.sensor.tachyon_sensitive if carrier.sensor else 1.0)
	_order(galaxy, commander, carrier, was.params.spot, middle + aside * maxf(ASIDE, reach - EDGE_MARGIN),
			"Hide from a stronger force at the edge of the beam's signal", true)


## Whether something strong was seen within HIDE_TICKS, by [param order].
static func danger_is_recent(order: Objective) -> bool:
	return NetworkTime.tick - int(order.params.alarm) <= HIDE_TICKS


## [param carrier] comes out of hiding: back to its place, or with none to the nearest free one.
static func come_out(galaxy: Galaxy, commander: Character, carrier: Ship) -> void:
	var here := place_of(galaxy, order_of(galaxy, carrier))
	if here and CommanderRaid.gate_is_guarded(carrier.faction, here.mark):
		here = {}
	_go_to(galaxy, commander, carrier, here if here else _nearest(galaxy, carrier, CommanderRaid.routes_for(galaxy, carrier.faction)))


# Where -------------------------------------------------------------------------

## The raiding place [param order] is for (CommanderRaid.routes), or empty.
static func place_of(galaxy: Galaxy, order: Objective) -> Dictionary:
	for route in CommanderRaid.routes(galaxy):
		if route.key == order.params.spot:
			return route
	return {}


## Whether [param carrier] has yet to get where [param order] sends it.
static func is_under_way(carrier: Ship, order: Objective) -> bool:
	return int(order.params.quiet_since) == 0 and not _is_there(carrier, order)


## Notes in [param carrier]'s order since when no cargo ship has come: since it arrived, or one was last seen.
static func note_quiet_time(galaxy: Galaxy, carrier: Ship) -> void:
	var order := order_of(galaxy, carrier)
	if int(order.params.quiet_since) == 0:
		galaxy.state.objectives.set_params(order.id, {"quiet_since": NetworkTime.tick})
	var seen: int = carrier.faction.top_faction.cargo_seen.get(order.params.spot, 0)
	if seen >= int(order.params.quiet_since) + SEEN_STEP:
		galaxy.state.objectives.set_params(order.id, {"quiet_since": seen})


## Whether [param carrier] has waited long enough where it is: QUIET_TICKS without a cargo ship, or the gate
## there is guarded now (or was all along, in a save from before 2027), and no raid out.
static func trade_is_quiet(galaxy: Galaxy, carrier: Ship) -> bool:
	var order := order_of(galaxy, carrier)
	var here := place_of(galaxy, order)
	return (NetworkTime.tick - int(order.params.quiet_since) > QUIET_TICKS
			or (not here.is_empty() and CommanderRaid.gate_is_guarded(carrier.faction, here.mark))) \
			and not _raid_is_out(galaxy, carrier)


## [param carrier] goes to its next place. False, and it stays, when no other is free.
static func move_on(galaxy: Galaxy, commander: Character, carrier: Ship) -> bool:
	var spot: String = order_of(galaxy, carrier).params.spot
	carrier.faction.top_faction.prowled[spot] = NetworkTime.tick  # Left last, so tried again last.
	var next := _next(galaxy, carrier, CommanderRaid.routes_for(galaxy, carrier.faction), spot)
	if next:
		_go_to(galaxy, commander, carrier, next)
	return not next.is_empty()


## To the place [param route]; with none (all taken), it stays where it is.
static func _go_to(galaxy: Galaxy, commander: Character, carrier: Ship, route: Dictionary) -> Objective:
	if route.is_empty():
		return _order(galaxy, commander, carrier, "", carrier.global_position, "Keep the ship where it is", false)
	var on_beam: Vector3 = route.on_beam
	var at := carrier.global_position
	if order_of(galaxy, carrier) or at.distance_to(on_beam) > THERE:
		_call_home(galaxy, carrier, "carrier moves")
	# On the side of the beam it is on; where it is, when that will do.
	var aside: Vector3 = at - on_beam
	aside -= route.out * aside.dot(route.out)
	if aside.length() < 1.0:
		aside = (route.out as Vector3).cross(Vector3.RIGHT if absf(route.out.y) > 0.9 else Vector3.UP)
	return _order(galaxy, commander, carrier, route.key, on_beam + aside.normalized() * ASIDE,
			"Keep the ship beside the beam, %d km from %s" % [roundi(CommanderRaid.STRIKE / 1000.0), route.name], false)


static func _order(galaxy: Galaxy, commander: Character, carrier: Ship, spot: String,
		position: Vector3, text: String, hiding: bool) -> Objective:
	var was := order_of(galaxy, carrier)
	if was:
		galaxy.state.objectives.cancel(was.id)
	Log.log([carrier.name, ": ", text], Log.MessageType.INFO)
	return galaxy.state.objectives.assign(Objective.Type.HOLD_STATION, commander.pilot_id, _helmsman(carrier).pilot_id,
			carrier.faction_id, {
				"anchor_ship_id": carrier.ship_id,
				"system": String(System.find_for(carrier).name),
				"position": position,
				"spot": spot,
				"quiet_since": 0,
				"hiding": hiding,
				"alarm": NetworkTime.tick,
			}, text)


## The free place nearest [param carrier]; empty when none is free.
static func _nearest(galaxy: Galaxy, carrier: Ship, routes: Array[Dictionary]) -> Dictionary:
	var best := {}
	var taken := _taken(galaxy, carrier)
	var nearest := INF
	for route in routes:
		var d := carrier.global_position.distance_to(route.on_beam)
		if d < nearest and not taken.has(route.key):
			best = route
			nearest = d
	return best


## Where [param carrier] goes from [param from]: the free place its side last saw a cargo ship
## at, within twice QUIET_TICKS, else the one it left longest ago (never yet, the nearest). Empty
## when no other is free.
static func _next(galaxy: Galaxy, carrier: Ship, routes: Array[Dictionary], from: String) -> Dictionary:
	var side := carrier.faction.top_faction
	var taken := _taken(galaxy, carrier)
	var free := routes.filter(func(r: Dictionary) -> bool: return r.key != from and not taken.has(r.key))
	var best := {}
	for route: Dictionary in free:
		if not side.cargo_seen.has(route.key):
			continue
		var seen: int = side.cargo_seen[route.key]
		if NetworkTime.tick - seen < 2 * QUIET_TICKS and (best.is_empty() or seen > side.cargo_seen[best.key]):
			best = route
	if best:
		return best
	for route: Dictionary in free:
		if best.is_empty():
			best = route
			continue
		var left: int = side.prowled.get(route.key, -1)
		var best_left: int = side.prowled.get(best.key, -1)
		if left < best_left or (left == best_left and carrier.global_position.distance_to(route.on_beam) \
				< carrier.global_position.distance_to(best.on_beam)):
			best = route
	return best


## The places other carriers of [param carrier]'s side have, by key.
static func _taken(galaxy: Galaxy, carrier: Ship) -> Dictionary:
	var out := {}
	for o in galaxy.state.objectives.all():
		if o.type == Objective.Type.HOLD_STATION and o.faction_id == carrier.faction_id \
				and o.params.anchor_ship_id != carrier.ship_id \
				and CrewOrders.ship_by_id(galaxy, o.params.system, o.params.anchor_ship_id):
			out[o.params.spot] = true
	return out


# What it sees ------------------------------------------------------------------

## Notes at which places [param side] sees hostile cargo ships on their way in.
static func note_cargo(galaxy: Galaxy, side: Faction) -> void:
	var routes := CommanderRaid.routes(galaxy)
	for ship in CommanderRaid.seen_by(side):
		if not RaidDuty.is_cargo_ship(ship) or System.find_for(ship) != galaxy.zones.hyperspace() \
				or not Hostility.attacks(side, ship.faction_to(side), ship):
			continue
		for route in routes:
			if CommanderRaid.is_coming(ship.global_position, ship.linear_velocity, route):
				side.top_faction.cargo_seen[route.key] = NetworkTime.tick


static func _is_there(carrier: Ship, order: Objective) -> bool:
	return carrier.global_position.distance_to(order.params.position) <= THERE


static func _raid_is_out(galaxy: Galaxy, carrier: Ship) -> bool:
	return galaxy.state.objectives.all().any(func(o: Objective) -> bool:
			return o.type == Objective.Type.RAID and o.params.anchor_ship_id == carrier.ship_id)


## [param carrier]'s scout and raid come home.
static func _call_home(galaxy: Galaxy, carrier: Ship, why: String) -> void:
	for o in galaxy.state.objectives.all():
		if o.type in [Objective.Type.RAID, Objective.Type.SCOUT] and o.params.anchor_ship_id == carrier.ship_id \
				and not o.params.has("ended"):
			RaidDuty.finish(galaxy, o, why)


## Who flies [param carrier]: a player too. Null with nobody at the helm.
static func _helmsman(carrier: Ship) -> Character:
	for c in carrier.get_crew():
		if not c.is_queued_for_deletion() and c.current_console \
				and c.current_console.get_capability(HelmCapability):
			return c
	return null
