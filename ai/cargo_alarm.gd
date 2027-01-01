class_name CargoAlarm
extends RefCounted
## Server: a threatened cargo shuttle runs, and goes on with its CARGO_RUN once the
## threat is gone (#75; owner, 2026-12-25). Functions only: the cargo tree's tasks
## (WatchForThreats, OutrunThreat), WaitUntilClear aboard a station, and CargoRun call these.
##
## In a star system an armed hostile within SEEN_WITHIN is enough: it runs to the nearest
## station or warship of its side and docks, or waits beside it when there is no room.
## CargoRun.destination is that place while it runs, so the tree flies and docks there as
## anywhere else; the run's step doesn't change, so its goods and money stay as they are.
##
## In hyperspace it runs only once hit (owner): there it is caught while it brakes for a
## beacon, so it stops braking and flies past, off to the side. Running on sight, it got
## away from every raid whole, and Raiders had nothing to do.
##
## With an escort or a player's fighter near it doesn't run: it trusts them (is_guarded).
##
## Only what its side's sensors know counts (Engagement.seen_by_side), as the ships pass
## for: one with a hacked transponder is no threat until its cover is blown.
##
## All of it is in the order, as plain values a save can hold: "alarm" (State), "alarm_since"
## and "alarm_seen" (ticks: when it began to run, a threat last seen), "refuge_id" (0 in
## hyperspace) and "run_way" (hyperspace: the way it flies).

## IGNORES: it ran for LONGEST_TICKS and goes on although the threat is there.
enum State { CALM, RUNS, IGNORES }

## How near an armed hostile makes a shuttle run, m (owner). Its own sensors see a fighter
## about as far, half that in hyperspace.
const SEEN_WITHIN := 10_000.0
## It goes on when no threat was seen near for this long (a minute; owner)...
const CLEAR_TICKS := 3600
## ...and after this long in any case (10 minutes; owner), or one Raider could stop a
## station's trade by staying near. Alarms less than this apart count as one, or one who
## waits on its way would turn it back every time it set out again.
const LONGEST_TICKS := 36_000
## How far ahead the point is that it flies at in hyperspace, m: it never gets there.
const FAR := 1_000_000.0
## While it runs, a guard has to be this much of EscortDuty.LEASH near for it to stop, or
## one flying at the edge would turn it round twice a second.
const GUARD_IS_BACK := 0.8
## Slower than this (m/s) in hyperspace, the way it flies is no guide.
const UNDER_WAY := 50.0


static func is_running(run: Objective) -> bool:
	return int(run.params.get("alarm", State.CALM)) == State.RUNS


## The station or warship [param run]'s shuttle runs to, or null: it isn't running, it is
## in hyperspace, or that is gone.
static func refuge_of(galaxy: Galaxy, run: Objective) -> Ship:
	var id := int(run.params.get("refuge_id", 0))
	if id == 0 or not is_running(run):
		return null
	return CrewOrders.ship_by_id(galaxy, run.params.refuge_system, id)


## [param character], flying [param run]'s shuttle or waiting aboard its refuge, looks
## round: begins to run, or stops. [param hit]: the shuttle lost hull since the last look.
static func look(character: Character, galaxy: Galaxy, run: Objective, hit := false) -> void:
	var state := int(run.params.get("alarm", State.CALM))
	var threat := threat_to(character, galaxy)
	if state == State.CALM:
		if threat and not is_guarded(character, galaxy, run):
			_start(character, galaxy, run, threat, hit)
		return
	var now := NetworkTime.tick
	# While it ignores them nobody may have looked for long (it was aboard a station): then
	# one seen now is a new threat.
	if now - int(run.params.alarm_seen) >= CLEAR_TICKS and (threat == null or state == State.IGNORES):
		_stop(character, galaxy, run, State.CALM, "it is clear")
		return
	if threat:
		galaxy.state.objectives.set_params(run.id, {"alarm_seen": now})
	if state == State.IGNORES:
		return
	if is_guarded(character, galaxy, run):
		_stop(character, galaxy, run, State.CALM, "it has an escort")
	elif now - int(run.params.alarm_since) >= LONGEST_TICKS:
		_stop(character, galaxy, run, State.IGNORES, "it has waited long enough")
	elif (int(run.params.refuge_id) == 0) != (System.find_for(character.current_ship) == galaxy.zones.hyperspace()):
		_stop(character, galaxy, run, State.CALM, "it came out elsewhere")  # Through a vortex on its way.
	elif int(run.params.refuge_id) != 0 and refuge_of(galaxy, run) == null:
		_stop(character, galaxy, run, State.CALM, "its shelter is gone")  # The next look finds another.


## The nearest armed hostile [param character]'s side sees within SEEN_WITHIN of the ship
## they are aboard (of its hull, for a station), or null.
static func threat_to(character: Character, galaxy: Galaxy) -> Ship:
	var ship := character.current_ship
	var system := System.find_for(ship)
	if system == null or character.faction == null:
		return null
	var best: Ship = null
	var best_distance := SEEN_WITHIN + GunAim.reach_of(ship)
	for seen in Engagement.seen_by_side(character, galaxy):
		if seen.is_station or System.find_for(seen) != system or not Hostility.threatens(seen, character, system.arena):
			continue
		var d := ship.global_position.distance_to(seen.global_position)
		if d <= best_distance and is_armed(seen):
			best = seen
			best_distance = d
	return best


## Whether [param ship] has guns, a fighter's or turrets: most cargo ships have none.
static func is_armed(ship: Ship) -> bool:
	var guns := ship.get_node_or_null("Guns")
	return guns != null and guns.get_child_count() > 0


## Whether the ship [param character] is aboard has someone to fight for it: a fighter of
## its escort, or a player's armed small craft of its side (or passing for one), within
## EscortDuty.LEASH.
static func is_guarded(character: Character, galaxy: Galaxy, run: Objective) -> bool:
	var ship := character.current_ship
	var system := System.find_for(ship)
	if system == null:
		return false
	var near := EscortDuty.LEASH * (GUARD_IS_BACK if is_running(run) else 1.0) + GunAim.reach_of(ship)
	var escort := EscortDuty.order_for(galaxy, int(run.params.craft_id))
	for other in system.get_ships():
		if other == ship or other.is_station or other.is_capital or other.is_queued_for_deletion() \
				or ship.global_position.distance_to(other.global_position) > near \
				or not is_armed(other):
			continue
		for c in other.get_crew():
			if c.is_player():
				if c.player_connected and DockingPolicy.piloted_by(c) == other and DockingPolicy.same_side(ship, other):
					return true
			elif escort and c.pilot_id in escort.claims:
				return true
	return false


## The nearest station or warship of [param ship]'s side in its system with a bay it fits
## (a Hyperion's are too small for a cargo shuttle), or null.
static func nearest_refuge(ship: Ship) -> Ship:
	var best: Ship = null
	var best_distance := INF
	for other in System.find_for(ship).get_ships():
		if other == ship or not (other.is_station or other.is_capital) or not other.accepts_docking \
				or other.is_queued_for_deletion() or not DockingPolicy.same_side(other, ship) \
				or BayApproach.to(other, ship.global_position).is_empty() or not DockingPolicy.fits(other, ship):
			continue
		var d := ship.global_position.distance_to(other.global_position)
		if d < best_distance:
			best = other
			best_distance = d
	return best


## Aboard [param character]'s station with nothing to do for [param run] there: whether
## the shuttle stays in, because it ran here and it isn't clear yet.
static func waits_aboard(character: Character, galaxy: Galaxy, run: Objective) -> bool:
	if is_running(run):
		look(character, galaxy, run)
	return is_running(run)


static func _start(character: Character, galaxy: Galaxy, run: Objective, threat: Ship, hit: bool) -> void:
	var ship := character.current_ship
	if ship.is_spawning or ship.is_queued_for_deletion() or ship.rides.entry or character.ai_pilot.threading():
		return  # On its way through a vortex: nobody follows it there.
	var now := NetworkTime.tick
	var since := now
	if run.params.has("alarm_since") and now - int(run.params.alarm_seen) < LONGEST_TICKS:
		since = int(run.params.alarm_since)
	if now - since >= LONGEST_TICKS:
		galaxy.state.objectives.set_params(run.id, {"alarm": State.IGNORES, "alarm_seen": now})
		return
	var changes := {"alarm": State.RUNS, "alarm_since": since, "alarm_seen": now, "refuge_id": 0}
	var system := System.find_for(ship)
	if system == galaxy.zones.hyperspace():
		if not hit or _is_at_exit(galaxy, run, ship):
			return
		changes.run_way = way_past(ship, threat)
	else:
		var refuge := nearest_refuge(ship)
		if refuge == null or not CargoRun.bay_around(ship, null).is_empty():
			return
		changes.refuge_id = refuge.ship_id
		changes.refuge_system = String(system.name)
	galaxy.state.objectives.set_params(run.id, changes)
	var where := refuge_of(galaxy, run)
	Log.log([character.name, " runs from ", threat.name, " to " + where.name if where else " past the gate"],
			Log.MessageType.INFO)


## Whether [param ship] is within the arrival range of the beacon it is bound for: its gate opens
## for it there, and Raiders keep off that vortex, so it goes on in.
static func _is_at_exit(galaxy: Galaxy, run: Objective, ship: Ship) -> bool:
	var there := CargoRun.system_to_reach(galaxy, run, ship)
	var route := NpcTravel.beacon_route(galaxy, there.name) if there else null
	return route != null and ship.global_position.distance_to(there.hyperspace_point) <= route.arrival_range


## The way [param ship] flies past the gate in hyperspace: on as it goes, but as much away
## from [param threat] to the side, so that it doesn't meet the gate's vortex.
static func way_past(ship: Ship, threat: Ship) -> Vector3:
	var ahead := ship.linear_velocity
	if ahead.length() < UNDER_WAY:
		ahead = -ship.global_basis.z
	ahead = ahead.normalized()
	var aside := ship.global_position - threat.global_position
	aside -= ahead * aside.dot(ahead)
	if aside.length() < 1.0:
		aside = ahead.cross(Vector3.UP if absf(ahead.y) < 0.9 else Vector3.RIGHT)
	return (ahead + aside.normalized()).normalized()


static func _stop(character: Character, galaxy: Galaxy, run: Objective, state: State, why: String) -> void:
	if is_running(run):
		Log.log([character.name, " goes on with its run: ", why], Log.MessageType.INFO)
	galaxy.state.objectives.set_params(run.id, {"alarm": state, "refuge_id": 0})
