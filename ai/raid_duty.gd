class_name RaidDuty
extends RefCounted
## Server: a RAID order's rules in flight (#74; owner, 2026-12-24), without nodes of its
## own (the raid tree's tasks and Engagement call this). CommanderRaid decides when and
## on whom. Raider fighters wait beside the beam where cargo ships brake for a beacon,
## run with the prey as it comes, shoot until it has dumped about half its cargo, then
## go home to their carrier. Any of them left in a star system goes out by its gate first, over or
## not: there is nothing for them to do there yet.
##
## They know only what their side's sensors see: the prey's place and hull count only
## while it is in the picture (Engagement.seen_by_side).
##
## Whoever has the prey in its guns shoots at it, one of them a tick, and only while all
## the shots on their way could hit and leave it over SPARED: more would destroy it. The
## first of the pilots left keeps to the prey; the others turn on armed ships that come near.

## Hull (share of its full) under which a cargo ship is let go: it has dropped four
## tenths of its cargo by then, the fifth comes at a tenth of hull (CargoDump). "About
## half its cargo" (owner).
const SPARED := 0.2
## How near the prey, or itself, an armed hostile must be for one of the others to fight it, m.
const COVER := 5000.0
## The prey not seen for this long (4 minutes) is lost: the scout may see it well before
## the raid does.
const LOST_TICKS := 14_400
## No raid lasts longer (10 minutes).
const LONGEST_TICKS := 36_000
## With this many of its fighters lost or too damaged, the rest go home.
const HEAVY_LOSSES := 2
## Coming up from behind faster than this (m/s), further off than NEAR (m), they run with
## the prey rather than turn their guns on it: at one that flies past there are some 4 s to
## shoot, and it is at the gate before they have caught up.
const FASTER_BY := 120.0
const NEAR := 3000.0
## How cargo ships fly along the beam (course), measured of cargo shuttles: out of the
## gate they speed up this hard, m/s², to this speed, m/s, and brake for the next beacon
## this hard, evenly, to stop there.
const PREY_SPEEDS_UP := 9.0
const PREY_CRUISES := 1350.0
const PREY_BRAKES := 5.9
## Going this many times as fast as one that brakes for the beacon could, it isn't stopping
## there, nor turning by much (#109): it flies on, and no fighter gets up to its speed in time.
const TOO_FAST := 1.2
## Why a raid on such a one ends (why_over).
const TOO_FAST_ENDS := "prey flies on, too fast to catch"
## How much too early they start to run, m: late, it is gone; early, they coast a while (must_burn).
const EARLY := 3000.0
## Nearly as fast as the prey (within this, m/s) and this near it, m, they keep their speed
## though nobody sees it (keeps_pace).
const PACE := 250.0
const BESIDE := 10_000.0
## Its distance when it is only FASTER_BY faster, m: from there the fight closes in.
const LEAD := 2000.0
## Within this of level with where it is going, a pilot leaves the beam (fly_along), m.
const LEVEL := 3000.0
## A place to fly to that has moved this far is given again, m.
const MOVED := 500.0
## This near its carrier a pilot flies clear of the hull first, m: following a beam it
## avoids none, and pushed against it, with the bay blocked.
const CLEAR := 1500.0
## They break off while they can still stop this far from the beacon, m.
const GATE_MARGIN := 3000.0
## Time a fighter needs to turn tail-first, s (measured).
const TURN_SECONDS := 7.0
## Near enough to its carrier to ask to dock (inside DeckControl.CLEARANCE_RANGE), m, and
## slow enough, m/s.
const NEAR_HOME := 9000.0
const SLOW := 100.0
## The prey seen this short a while ago (20 s) and no longer there is gone, not hidden.
const GONE_TICKS := 1200
## Left in a star system, they wait for its gate this far from it, m: an armed ship nearer than 10 km
## makes cargo ships run (CargoAlarm), and their sensors see it about as far.
const KEEP_AWAY := 12_000.0
## Between the places two of them wait at there, m.
const AWAY_APART := 400.0
## One near the gate goes off to wait only if the gate takes this much longer than the way to it, s:
## for less it would only turn round.
const WORTH_LEAVING := 60.0


## The RAID order [param character] holds, or null.
static func held_by(character: Character, galaxy: Galaxy) -> Objective:
	var held := CrewOrders.held_claim(character, galaxy) if character and galaxy else null
	return held if held and held.type == Objective.Type.RAID else null


## The RAID or SCOUT order [param character] holds, or null.
static func held_or_scouting(character: Character, galaxy: Galaxy) -> Objective:
	var held := CrewOrders.held_claim(character, galaxy) if character and galaxy else null
	return held if held and held.type in [Objective.Type.RAID, Objective.Type.SCOUT] else null


## Sends [param character]'s ship to [param point], beside [param order]'s beam: along the
## beam while that is far, at the speed it allows; then straight there.
static func fly_along(character: Character, order: Objective, point: Vector3) -> void:
	var pilot := character.ai_pilot
	var beacon: Vector3 = order.params.beacon
	var out: Vector3 = order.params.out
	var level := beacon + out * (point - beacon).dot(out)
	var at := character.current_ship.global_position
	var home := home_of(Galaxy.find_for(character), order)
	var clear := home == null or at.distance_to(home.global_position) > CLEAR
	if clear and absf((at - level).dot(out)) > LEVEL:
		if not pilot.following_beam_to(level):
			pilot.follow_beam(level, 0.0)
	elif not pilot.has_route() or pilot.current_target().distance_to(point) > MOVED:
		pilot.fly_to(point)


## Whether [param ship] is one raids are for: it carries cargo and drops it when damaged.
static func is_cargo_ship(ship: Ship) -> bool:
	return not ship.is_station and ship.get_component(CargoDump) != null


## [param order]'s prey if [param side] sees it now, else null.
static func prey_of(order: Objective, side: Faction) -> Ship:
	for ship in CommanderRaid.seen_by(side):
		if ship.ship_id == order.params.get("prey_id", 0):
			return ship
	return null


## Whether a cargo ship [param along] metres from its beacon at [param speed] is going too fast there to be
## caught: one that only passes on its way to another, almost straight on. (One that turns by more
## than some 50 degrees brakes like one that stops, until 20 km from it.)
static func is_too_fast(along: float, speed: float) -> bool:
	return speed > TOO_FAST * sqrt(2.0 * PREY_BRAKES * maxf(along, 0.0))


## Whether [param prey], not hit yet, turns out to fly on past [param order]'s beacon too fast
## (is_too_fast). Once hit it may run (OutrunThreat), with the raid beside it.
static func _flies_past(order: Objective, prey: Ship) -> bool:
	var out: Vector3 = order.params.out
	return prey.health >= prey.max_health \
			and is_too_fast((prey.global_position - order.params.beacon).dot(out), -prey.linear_velocity.dot(out))


## Whether [param prey] has given up enough of its cargo.
static func is_spared(prey: Ship) -> bool:
	return prey.health < prey.max_health * SPARED


# Fighting ----------------------------------------------------------------------

## Whom [param character] fights on [param order]: the first of its pilots left only the
## prey; the others an armed hostile near, else the prey too. Null when it is over, or the
## prey not seen or still coming up fast (WaitForPrey runs with it), or it must turn back
## before the gate, which is noted here (turned_back): a fighting pilot asks this about once a second.
static func target_for(character: Character, galaxy: Galaxy, order: Objective, current: Ship) -> Ship:
	var ship := character.current_ship
	if is_over(galaxy, order) or System.find_for(ship) != galaxy.zones.hyperspace():
		return null
	if not turned_back(order, character.pilot_id) and nears_gate(ship, order):
		galaxy.state.objectives.set_params(order.id,
				{"turned": order.params.get("turned", []) + [character.pilot_id]})
	if turned_back(order, character.pilot_id):
		return null
	var prey := prey_of(order, character.faction)
	if first_of(galaxy, order) != character.pilot_id:
		var enemy := _armed_near(character, galaxy, prey, current)
		if enemy:
			return enemy
	return prey if prey and (prey == current or not comes_up(ship, prey.global_position, prey.linear_velocity)) else null


## How fast something at [param at] going at [param velocity] comes nearer to [param ship], m/s.
static func closing_on(ship: Ship, at: Vector3, velocity: Vector3) -> float:
	return (ship.linear_velocity - velocity).dot(ship.global_position.direction_to(at))


## Whether [param ship], waiting, must turn and run now to be going as fast as a prey at
## [param at], going at [param velocity], when it comes past (or FASTER_BY less).
static func must_run(ship: Ship, at: Vector3, velocity: Vector3) -> bool:
	var closing := closing_on(ship, at, velocity)
	return closing > 0.0 and ship.global_position.distance_to(at) \
			<= closing * TURN_SECONDS + _run_up(ship, closing) + EARLY


## Whether [param ship], running, must burn to be so in time; else it coasts and lets the
## prey come up. So a start too early, or a prey that brakes otherwise than expected, evens
## out on the way.
static func must_burn(ship: Ship, at: Vector3, velocity: Vector3) -> bool:
	return ship.global_position.distance_to(at) <= _run_up(ship, closing_on(ship, at, velocity)) + LEAD


## How far a prey coming nearer at [param closing] does so until that is FASTER_BY, with
## [param ship] burning all it can.
static func _run_up(ship: Ship, closing: float) -> float:
	var gain: float = Steering.accelerations(ship).forward * 0.9 + PREY_BRAKES
	return maxf(closing * closing - FASTER_BY * FASTER_BY, 0.0) / (2.0 * gain)


## Whether a prey at [param at], going at [param velocity], still comes up too fast on
## [param ship] to fight it.
static func comes_up(ship: Ship, at: Vector3, velocity: Vector3) -> bool:
	return ship.global_position.distance_to(at) > NEAR and closing_on(ship, at, velocity) > FASTER_BY


## Whether [param ship] is already beside a prey at [param at] and about as fast ([param
## velocity]): with it out of sight for a moment, it keeps its speed. Back at its waiting place
## it would never catch up again.
static func keeps_pace(ship: Ship, at: Vector3, velocity: Vector3) -> bool:
	return ship.global_position.distance_to(at) <= BESIDE and (ship.linear_velocity - velocity).length() <= PACE \
			and ship.linear_velocity.length() > PACE


## Where [param order]'s prey should be by now and how fast it goes, from where its side
## last saw it: {"at", "velocity"}. The scout sees it minutes before the raid can. Only a
## guess (course): a player may fly otherwise.
static func expected(order: Objective) -> Dictionary:
	var out: Vector3 = order.params.out
	var from: Vector3 = order.params.get("seen_at", order.params.position)
	var along: float = (from - order.params.beacon).dot(out)
	var speed := maxf(order.params.get("seen_speed", 0.0), 1.0)  # As course takes it.
	var t := (NetworkTime.tick - int(order.params.seen)) / 60.0
	for phase in course(along, speed):
		var dt := minf(t, phase.x)
		along -= speed * dt + phase.y * dt * dt / 2.0
		speed += phase.y * dt
		t -= dt
	return {"at": order.params.beacon + out * along, "velocity": -out * speed}


## How a cargo ship [param along] metres from its beacon, going there at [param speed], flies
## the rest: up to its cruise, on at that, then braking to stop there. In order, each
## Vector2(seconds, acceleration); on a short beam it brakes before it has got to its cruise.
static func course(along: float, speed: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	along = maxf(along, 1.0)
	speed = maxf(speed, 1.0)
	if speed * speed < 2.0 * PREY_BRAKES * along:
		# Where it must brake, if it speeds up until then.
		var top := sqrt(speed * speed + 2.0 * PREY_SPEEDS_UP * (2.0 * PREY_BRAKES * along - speed * speed)
				/ (2.0 * (PREY_SPEEDS_UP + PREY_BRAKES)))
		top = minf(top, maxf(PREY_CRUISES, speed))
		out.append(Vector2((top - speed) / PREY_SPEEDS_UP, PREY_SPEEDS_UP))
		along -= (top * top - speed * speed) / (2.0 * PREY_SPEEDS_UP)
		speed = top
		var cruise := maxf(along - speed * speed / (2.0 * PREY_BRAKES), 0.0)
		out.append(Vector2(cruise / speed, 0.0))
		along -= cruise
	out.append(Vector2(2.0 * along / speed, -speed * speed / (2.0 * along)))
	return out


## How long until a cargo ship [param along] metres from its beacon, going there at
## [param speed], is [param to] metres from it, s (course).
static func seconds_until(along: float, speed: float, to: float) -> float:
	var t := 0.0
	for phase in course(along, speed):
		var flown := speed * phase.x + phase.y * phase.x * phase.x / 2.0
		var left := along - to
		if left <= flown:
			return t + (left / speed if phase.y == 0.0 \
					else (sqrt(maxf(speed * speed + 2.0 * phase.y * left, 0.0)) - speed) / phase.y)
		t += phase.x
		along -= flown
		speed += phase.y * phase.x
	return t


static func _armed_near(character: Character, galaxy: Galaxy, prey: Ship, current: Ship) -> Ship:
	var ship := character.current_ship
	var best: Ship = null
	var best_distance := INF
	for seen in Engagement.seen_by_side(character, galaxy):
		if seen.is_capital or seen.is_station or is_cargo_ship(seen) or System.find_for(seen) != System.find_for(ship) \
				or not Hostility.hostile_to(character, seen, false):
			continue
		var d := ship.global_position.distance_to(seen.global_position)
		if d > COVER and (prey == null or prey.global_position.distance_to(seen.global_position) > COVER):
			continue
		if seen == current:
			return current
		if d < best_distance:
			best = seen
			best_distance = d
	return best


## The first of [param order]'s pilots still on it and out flying; 0 with none.
static func first_of(galaxy: Galaxy, order: Objective) -> int:
	for id: int in order.params.get("places", []):
		if id in _fit(order) and _flying(galaxy, id) and not turned_back(order, id):
			return id
	return 0


## Whether [param character], its aim good, may pull the trigger (Character._apply_input).
## At its raid's prey they take turns, a step each, so that each counts the others' shots,
## and fire only while every shot on its way could hit and still leave it over the line it
## is let go at.
static func may_fire(character: Character) -> bool:
	var target := character.ai_pilot.engaged_target()
	if target == null or not is_cargo_ship(target):
		return true
	var order := held_by(character, Galaxy.find_for(character))
	if order == null or target.ship_id != order.params.get("prey_id", 0):
		return true
	var places: Array = order.params.places
	# Turns by the steps its ship flies (Ship.step_ticks): it sees no other ticks.
	return NetworkTime.tick / character.current_ship.step_ticks % places.size() == places.find(character.pilot_id) \
			and target.health - damage_coming(target, character.faction) >= target.max_health * SPARED


## The most that shots of [param side] on their way to [param target] can still do to it.
static func damage_coming(target: Ship, side: Faction) -> float:
	var system := System.find_for(target)
	var total := 0.0
	for shot in system.shots.all() if system else ([] as Array[Shot]):
		if shot.side != side:
			continue
		var to_target := target.global_position - shot.position_at(NetworkTime.tick)
		if to_target.dot(shot.velocity - target.linear_velocity) > 0.0:
			total += shot.damage
	return total


# The way home from a star system ------------------------------------------------

## Whether [param character]'s ship is in a star system, where a raid's way home begins at the gate.
static func is_in_a_system(character: Character, galaxy: Galaxy) -> bool:
	var here := System.find_for(character.current_ship) if character.current_ship else null
	return here != null and here != galaxy.zones.hyperspace()


## Whether [param character], in a star system, has no way or no reason to go home to [param order]'s
## carrier by the gate: there is no gate, or that carrier is gone and another that takes them is here.
static func is_cut_off(character: Character, galaxy: Galaxy, order: Objective) -> bool:
	if not is_in_a_system(character, galaxy):
		return false
	var ship := character.current_ship
	return NpcTravel.gate_for(ship, 0) == null or (home_of(galaxy, order) == null \
			and System.find_for(ship).nearest_carrier_for(character, ship, true) != null)


## Whether [param ship], on its way home by [param gate], keeps away from it for now: it recharges, or
## lets a ship out, for longer than the way there takes. [param waiting]: it is away already; it sets
## out in time to be there as the gate is ready, and not for an opening it would miss. How long the
## gate recharges it tells anyone who asks within its range; further off they fly there to find out.
static func keeps_away(ship: Ship, gate: SpaceObject, waiting: bool) -> bool:
	var drive := gate.get_component(JumpDrive) as JumpDrive
	var control := gate.get_component(JumpGateControl) as JumpGateControl
	if drive == null or control == null or ship.global_position.distance_to(gate.global_position) > control.request_range:
		return false
	var there := CommanderRaid.START_AND_STOP_SECONDS \
			+ ship.global_position.distance_to(NpcTravel.approach_point(gate)) / Steering.CRUISE_SPEED
	if drive.target == TimedEffect.Target.OPEN:
		# For a ship coming out: at once, however far off, or it meets them on its way.
		return drive.direction() == JumpVortex.Direction.EXIT or (waiting and there > control.idle_close_seconds)
	return drive.recharge_left() * NetworkTime.ticktime > there + (0.0 if waiting else WORTH_LEAVING)


## Where [param ship], the [param place]th of its raid, waits for [param gate]: KEEP_AWAY from it, on
## the side it is on, square to the way ships come out. System space, now.
static func place_away(ship: Ship, gate: SpaceObject, place: int) -> Vector3:
	var axis := (gate.get_node("VortexMouth") as Node3D).global_basis.z.normalized()
	var aside := ship.global_position - gate.global_position
	aside -= axis * aside.dot(axis)
	if aside.length() < 1.0:
		aside = axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT)
	aside = aside.normalized()
	return gate.global_position + aside * KEEP_AWAY + aside.cross(axis) * AWAY_APART * place


# Its end -----------------------------------------------------------------------

## Whether [param order] is over. Once found so (finish), it stays so. A SCOUT order is when
## its commander calls it home, a player takes command, or its carrier is gone.
static func is_over(galaxy: Galaxy, order: Objective) -> bool:
	return order.is_closed() or order.params.has("ended") or why_over(galaxy, order) != ""


## Why [param order] ends now, or "".
static func why_over(galaxy: Galaxy, order: Objective) -> String:
	if home_of(galaxy, order) == null:
		return "carrier is gone"
	if order.type == Objective.Type.SCOUT:
		# Nobody would call it home any more.
		return "carrier has a player in command" if CommanderRaid.player_commands(home_of(galaxy, order)) else ""
	if NetworkTime.tick - int(order.params.since) > LONGEST_TICKS:
		return "time is up"  # Whatever it sees: one that never ended would block all later ones.
	if _losses(order) >= HEAVY_LOSSES:
		return "losses are too heavy"
	var side := galaxy.factions.get_by_id(order.faction_id)
	var prey := prey_of(order, side)
	if not (prey and is_spared(prey)) and _all_turned_back(order):
		return "gate is too near"
	if prey and not Hostility.attacks(side, prey.faction_to(side), prey):
		return "prey is no enemy now"  # Their score rose (FactionScores).
	if prey and _flies_past(order, prey):
		return TOO_FAST_ENDS
	if prey:
		return "prey has given up its cargo" if is_spared(prey) else ""
	var unseen := NetworkTime.tick - int(order.params.seen)
	# Seen just now and no longer there: destroyed, or gone into the gate.
	if unseen < GONE_TICKS and not CommanderRaid.is_in_hyperspace(galaxy, order.params.prey_id):
		return "prey is gone"
	return "prey is lost" if unseen > LOST_TICKS else ""


## Whether [param ship], turning now and braking all it can, would only just stop
## GATE_MARGIN from [param order]'s beacon: its gate's vortex is there.
static func nears_gate(ship: Ship, order: Objective) -> bool:
	var out: Vector3 = order.params.out
	var speed := -ship.linear_velocity.dot(out)
	var brake: float = Steering.accelerations(ship).forward * 0.9
	return speed > SLOW and (ship.global_position - order.params.beacon).dot(out) \
			< GATE_MARGIN + speed * TURN_SECONDS + speed * speed / (2.0 * brake)


## Whether pilot [param pilot_id] had to turn back before the gate: it is out of
## [param order], and flies home while the others go on.
static func turned_back(order: Objective, pilot_id: int) -> bool:
	return pilot_id in order.params.get("turned", [])


## How many of those sent on [param order] were shot down or went home damaged: not those
## who turned back and have docked.
static func _losses(order: Objective) -> int:
	var home: Array = order.params.get("turned", []).filter(func(id: int) -> bool: return not id in order.claims)
	return int(order.params.sent) - _fit(order).size() - home.size()


## Whether every pilot of [param order] still able to go on has turned back.
static func _all_turned_back(order: Objective) -> bool:
	return _fit(order).all(func(id: int) -> bool: return turned_back(order, id))


## Whether [param character] is near [param home] and slow enough to ask to dock (against
## it, or against nothing: a player may fly the carrier fast): a clearance
## holds the carrier's only bay, and lapses.
static func is_back(character: Character, home: Ship) -> bool:
	var ship := character.current_ship
	return ship.global_position.distance_to(home.global_position) <= NEAR_HOME \
			and minf((ship.linear_velocity - ship.reference_velocity()).length(),
			(ship.linear_velocity - home.linear_velocity).length()) <= SLOW


## Notes that [param order]'s side sees its prey now, if it does: its pilots do (RaidIsOver),
## and its commander, as either may be alone.
static func note_seen(galaxy: Galaxy, order: Objective) -> void:
	if order.type != Objective.Type.RAID:
		return
	var prey := prey_of(order, galaxy.factions.get_by_id(order.faction_id))
	if prey:
		galaxy.state.objectives.set_params(order.id, {"seen": NetworkTime.tick, "seen_at": prey.global_position,
				"seen_speed": -prey.linear_velocity.dot(order.params.out)})


## Pilot [param pilot_id] is too damaged to go on with [param order]: it counts as lost, and
## flies home.
static func hurt(galaxy: Galaxy, order: Objective, pilot_id: int) -> void:
	var those: Array = order.params.get("hurt", [])
	if not pilot_id in those:
		galaxy.state.objectives.set_params(order.id, {"hurt": those + [pilot_id]})


## The pilots still on [param order] and able to go on.
static func _fit(order: Objective) -> Array[int]:
	return order.claims.filter(func(id: int) -> bool: return not id in order.params.get("hurt", []))


## [param order] is over: those still aboard are done, those out fly home (the raid tree:
## HeadHome, then leave). The order stays open until the last is there, so the next raid
## waits for them. [param how]: why, when its commander ends it.
static func finish(galaxy: Galaxy, order: Objective, how := "") -> void:
	if not order.params.has("ended"):
		how = how if how else why_over(galaxy, order)
		galaxy.state.objectives.set_params(order.id, {"ended": how})
		Log.log([order, " is over: its ", how], Log.MessageType.INFO)
		if how == TOO_FAST_ENDS:
			CommanderRaid.raid_again(galaxy, order)
	for id: int in order.claims.duplicate():
		if not _flying(galaxy, id):
			leave(galaxy, order, id)


## Pilot [param pilot_id] leaves [param order] (a RAID or SCOUT) and docks at its carrier,
## or with that gone, or in another system without a way there, at another (EscortDuty.dock_anywhere).
## The last one out closes it.
static func leave(galaxy: Galaxy, order: Objective, pilot_id: int) -> void:
	var board := galaxy.state.objectives
	board.release(order.id, pilot_id)
	_close_open_slots(galaxy, order)
	var pilot := galaxy.zones.character_by_pilot_id(pilot_id)
	var ship := pilot.current_ship if pilot else null
	if ship == null:
		return
	if not _flying(galaxy, pilot_id):
		ship.deck.cancel_launch(pilot)
		return
	var carrier := home_of(galaxy, order)
	if carrier and System.find_for(carrier) == System.find_for(ship):
		board.assign(Objective.Type.DOCK, order.issuer_id, pilot_id, order.faction_id,
				{"carrier_id": carrier.ship_id, "system": String(System.find_for(ship).name)}, "Dock at " + carrier.name)
	else:
		EscortDuty.dock_anywhere(galaxy, order, pilot_id)


## Pilot [param pilot_id]'s ship was destroyed (SpawnService): off any raid or scouting, or
## it would launch for it again from wherever it wakes up.
static func lost(galaxy: Galaxy, pilot_id: int) -> void:
	for order in galaxy.state.objectives.claimed_by(pilot_id):
		if order.type in [Objective.Type.RAID, Objective.Type.SCOUT]:
			if order.type == Objective.Type.SCOUT:
				CommanderRaid.scout_lost(galaxy, order)
			galaxy.state.objectives.release(order.id, pilot_id)
			_close_open_slots(galaxy, order)


## Nobody takes the place of one who left; with nobody left it is closed.
static func _close_open_slots(galaxy: Galaxy, order: Objective) -> void:
	var board := galaxy.state.objectives
	if not order.claims.is_empty():
		board.set_slots(order.id, order.claims.size())
	elif String(order.params.get("ended", "")) == "prey has given up its cargo":
		board.complete(order.id)
	else:
		board.cancel(order.id)


static func _flying(galaxy: Galaxy, pilot_id: int) -> bool:
	var pilot := galaxy.zones.character_by_pilot_id(pilot_id)
	var ship := pilot.current_ship if pilot else null
	return ship != null and not ship.is_station and not ship.is_capital and not ship.is_queued_for_deletion()


## The carrier [param order]'s pilots came from, or null when it is gone.
static func home_of(galaxy: Galaxy, order: Objective) -> Ship:
	return CrewOrders.ship_by_id(galaxy, order.params.get("system", ""), order.params.get("anchor_ship_id", 0))
