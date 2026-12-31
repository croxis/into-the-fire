class_name NpcTravel
extends RefCounted
## Server: an NPC pilot carrying out a TRAVEL order (owner-approved plan,
## 2026-12-14), without nodes of its own: the travel tree's tasks
## (ai/trees/travel.tres, ai/tasks/travel/) call these.
##
## A jump makes a new character (ZoneTransfer: a new AiPilot, its metas gone),
## so nothing here remembers where the ship was: each leg is worked out from
## where it is now (leg), and the tree keeps only plain data on its blackboard
## (a gate's ship_id, never the gate). The order itself is on the board by
## pilot ID, which survives the jump.
##
## Origin leg (slices 1, 2): fly to a point APPROACH_DISTANCE outside the
## gate's vortex mouth, ask the gate to open (again while it recharges), wait
## for the vortex, go in. Hyperspace leg (slice 3): follow the beam to the
## destination's beacon (AiPilot.follow_beam), hold EXIT_HOLD_DISTANCE short of
## it in the calm zone, wait for the exit (asking the beacon's BeaconRoute), go
## in. In the destination system the order is done.

## Which part of the trip the ship is on.
enum Leg { ORIGIN, HYPERSPACE, DESTINATION }

## How far outside the gate's vortex mouth (along its axis) the pilot waits, m.
## Clear of the cone (it runs inward from the mouth) with room to line up.
const APPROACH_DISTANCE := 2000.0
## How slow, relative to the gate, a pilot at the approach point must be to
## count as settled there, m/s.
const SETTLED_SPEED := 10.0
## And this near its spot there, metres.
const SETTLED_WITHIN := 100.0
## How far short of the destination's beacon a pilot in hyperspace holds while
## its exit opens, m: well inside the calm zone (HyperspaceCurrents.CALM_WITHIN,
## 30 km), and twice VortexEntry.STAGE out from the mouth, which opens at the
## beacon facing it, so it goes in from where it waits.
const EXIT_HOLD_DISTANCE := 3000.0
## Ships waiting for the same vortex take places apart, or they jam together and miss
## it (free_spot): the middle, then this many on a ring round it, this wide (m), none
## nearer another's than SPOT_GAP. Big ships wait on a wider ring, SPOT_CLEAR (m) between
## their hulls whichever way they turn; SPOT_NEAR: how near the middle one counts.
const SPOTS := 8
const SPOT_RING := 200.0
const SPOT_GAP := 140.0
const SPOT_CLEAR := 50.0
const SPOT_NEAR := 1500.0
## And a ship takes a place it can fly to without passing one of those, or its place,
## nearer than this (m), or than touching for big ships.
const WAY_GAP := 100.0
## A trip's time in hyperspace besides the cruise along the beam, s: both gates
## opening, the rides, speeding up and braking (measured with a cargo shuttle).
const CROSSING_TIME := 150.0
## And for each beacon passed on the way, s: slowing for the turn there, and speeding up again.
const PASSING_TIME := 60.0


## Whether [param character] can fly a TRAVEL order: at a helm of a ship that
## moves (not a station).
static func can_travel(character: Character) -> bool:
	var ship := character.current_ship
	var console := character.current_console
	return ship != null and not ship.is_station and console != null \
			and console.get_capability(HelmCapability) != null


## [param character]'s TRAVEL order, or null. One assigned to it and not yet
## claimed is claimed now: an order given to this pilot comes before anything
## it took on its own (a patrol, an intercept), which it lets go.
static func order_for(character: Character, galaxy: Galaxy) -> Objective:
	var board := galaxy.state.objectives
	var held := board.claimed_by(character.pilot_id)
	for o in held:
		if o.type == Objective.Type.TRAVEL:
			return o
	for o in board.assigned_to(character.pilot_id):
		if o.type != Objective.Type.TRAVEL or not CrewOrders.can_do(character, o):
			continue
		for old in held:
			board.release(old.id, character.pilot_id)
			Log.log([character.name, " lets go of ", old, " to travel"], Log.MessageType.INFO)
		var refusal := board.claim(o.id, character.pilot_id, character.faction, galaxy.factions)
		if refusal:
			Log.log([character.name, " could not take ", o, ": ", refusal], Log.MessageType.WARNING)
			return null
		Log.log([character.name, " took ", o, ": ", o.description], Log.MessageType.INFO)
		return o
	return null


## Which leg of a trip to [param destination] (a system's name) [param ship] is
## on, from where it is.
static func leg(ship: Ship, destination: String, galaxy: Galaxy) -> Leg:
	var here := System.find_for(ship)
	if here and String(here.name) == destination:
		return Leg.DESTINATION
	if here and galaxy and here == galaxy.zones.hyperspace():
		return Leg.HYPERSPACE
	return Leg.ORIGIN


## The gate [param ship] leaves its system by: the one with ship_id
## [param via_gate_id] when given and there, else the nearest gate with a
## vortex. Null when its system has none.
static func gate_for(ship: Ship, via_gate_id: int) -> SpaceObject:
	var here := System.find_for(ship) if ship else null
	return gate_near(here, ship.global_position, via_gate_id) if here else null


## The gate of [param system] nearest [param at], or the one with ship_id
## [param via_gate_id] when given and there; null when it has none with a vortex.
static func gate_near(system: System, at: Vector3, via_gate_id := 0) -> SpaceObject:
	var best: SpaceObject = null
	for o in system.get_objects():
		var drive := o.get_component(JumpDrive) as JumpDrive
		if o.get_component(JumpGateControl) == null or drive == null or not drive.has_vortex() \
				or o.is_queued_for_deletion():
			continue
		if via_gate_id:
			if o.ship_id == via_gate_id:
				return o
			continue
		if best == null or o.global_position.distance_to(at) < best.global_position.distance_to(at):
			best = o
	return best


## Whether a ship in [param from] (hyperspace too) can get to [param to]: the same
## system, or by a gate out of the one, beams between their beacons, and the other's gate. A gate that
## recharges still counts.
static func can_reach(galaxy: Galaxy, from: System, to: System) -> bool:
	if from == null or to == null:
		return false
	if from == to:
		return true
	var hyperspace := galaxy.zones.hyperspace() if galaxy else null
	if hyperspace == null or to == hyperspace \
			or (from != hyperspace and gate_near(from, Vector3.ZERO) == null):
		return false
	var route := beacon_route(galaxy, String(to.name))
	return route != null and route.gate() != null and to.hyperspace_point.is_finite() \
			and (from == hyperspace or HyperspaceNav.joined(hyperspace, from.hyperspace_point, to.hyperspace_point))


## About how long a small ship takes from [param from] to [param to] (s), at
## Steering.CRUISE_SPEED and by the gates when they are in different systems;
## INF when there is no way.
static func seconds_between(galaxy: Galaxy, from: SpaceObject, to: SpaceObject) -> float:
	var start := System.find_for(from)
	var end := System.find_for(to)
	if not can_reach(galaxy, start, end):
		return INF
	if start == end:
		return from.global_position.distance_to(to.global_position) / Steering.CRUISE_SPEED
	var out := gate_near(start, from.global_position)
	var back := beacon_route(galaxy, String(end.name)).gate()  # Its beacon opens this one.
	if out == null or not start.hyperspace_point.is_finite():
		return INF
	var cruise := galaxy.zones.hyperspace().speed_limit * BeamFlight.SPEED_SHARE
	var way := HyperspaceNav.way(galaxy.zones.hyperspace(), start.hyperspace_point, end.hyperspace_point)
	return CROSSING_TIME + (way.size() - 1) * PASSING_TIME \
			+ HyperspaceNav.length_of(start.hyperspace_point, way) / cruise \
			+ (from.global_position.distance_to(out.global_position)
			+ to.global_position.distance_to(back.global_position)) / Steering.CRUISE_SPEED


## The gate in [param ship]'s system with ship_id [param gate_id], or null.
static func gate_by_id(ship: Ship, gate_id: int) -> SpaceObject:
	return gate_for(ship, gate_id) if gate_id else null


## Where a pilot waits to go through [param gate]'s vortex, in system space:
## APPROACH_DISTANCE out along the mouth's axis (+Z of its VortexMouth marker,
## since the cone runs along -Z).
static func approach_point(gate: SpaceObject) -> Vector3:
	return PatrolRoute.anchor_frame(gate) * approach_local(gate)


## approach_point relative to [param gate] (its anchor frame, PatrolRoute):
## a route point that moves with a gate on rails.
static func approach_local(gate: SpaceObject) -> Vector3:
	var mouth := gate.get_node("VortexMouth") as Node3D
	var in_gate := PatrolRoute.anchor_frame(gate).affine_inverse() * mouth.global_transform.orthonormalized()
	return in_gate * Vector3(0, 0, APPROACH_DISTANCE)


## A place no other ship waits at or flies to, for [param ship]: [param middle], or the
## nearest to it on the ring round that, square to [param axis] (system space), so ships
## coming in side by side don't cross; that full (big ships have room for four or so), on
## one twice as wide. Of those free, the first with a clear way to it (_way_clear), or the
## clearest. All taken: the middle.
##
## Only the later ship gives way, as it takes its place: nothing steers round another here.
static func free_spot(ship: Ship, middle: Vector3, axis: Vector3) -> Vector3:
	var taken: Array[Vector3] = []
	var gaps: Array[float] = []  # How far from each of those.
	var waiting: Array[Dictionary] = []  # Those by the middle: {at, to, gap} for _way_clear.
	var ring := SPOT_RING
	var system := System.find_for(ship)
	# Its own escorts make room for it: beside the middle it would not be on the axis.
	var galaxy := Galaxy.find_for(ship)
	var order := EscortDuty.order_for(galaxy, ship.ship_id) if galaxy else null
	for other: Ship in system.get_ships() if system else []:
		if other == ship or other.is_station or other.is_queued_for_deletion():
			continue
		if order and other.get_crew().any(func(c: Character) -> bool: return c.pilot_id in order.claims):
			continue
		var pilots := other.get_crew().filter(func(c: Character) -> bool:
				return not c.is_player() and c.current_console != null and c.ai_pilot.has_route())
		var at: Vector3 = pilots[0].ai_pilot.current_target() if pilots else other.global_position
		var gap := maxf(SPOT_GAP, ship.visual_radius() + other.visual_radius() + SPOT_CLEAR)
		taken.append(at)
		gaps.append(gap)
		if at.distance_to(middle) < SPOT_NEAR:
			ring = maxf(ring, gap)
			waiting.append({"at": other.global_position, "to": at,
					"gap": maxf(WAY_GAP, ship.visual_radius() + other.visual_radius())})
	var side := axis.cross(Vector3.UP if absf(axis.normalized().y) < 0.9 else Vector3.RIGHT).normalized()
	var spots: Array[Vector3] = [middle]
	for wide: float in [ring, 2.0 * ring]:
		var round_it: Array[Vector3] = []
		for i in SPOTS:
			round_it.append(middle + side.rotated(axis.normalized(), TAU * i / SPOTS) * wide)
		round_it.sort_custom(func(a: Vector3, b: Vector3) -> bool:
				return a.distance_squared_to(ship.global_position) < b.distance_squared_to(ship.global_position))
		spots.append_array(round_it)
	var best := middle
	var clearest := -1.0
	for spot in spots:
		# 1 m of play: a place on the ring is just that far from the middle.
		if not range(taken.size()).all(func(i: int) -> bool: return taken[i].distance_to(spot) > gaps[i] - 1.0):
			continue
		var clear := 1.0
		for other in waiting:
			clear = minf(clear, _way_clear(ship.global_position, spot, other))
		if clear > clearest:
			best = spot
			clearest = clear
	return best


## How clear the straight way [param from] a ship [param to] a place is of [param other],
## which flies from its "at" to its "to": 1 when they stay its "gap" apart, less the nearer
## they pass. Whenever each gets there, neither passes the other's place; and flying at the
## same speed they don't meet on the way. A ship already nearer than that only has to come
## no nearer, or every place would look as bad.
static func _way_clear(from: Vector3, to: Vector3, other: Dictionary) -> float:
	var at: Vector3 = other.at
	var goal: Vector3 = other.to
	var gap: float = other.gap
	var by_its := goal.distance_to(Geometry3D.get_closest_point_to_segment(goal, from, to))
	var by_ours := to.distance_to(Geometry3D.get_closest_point_to_segment(to, at, goal))
	# Seen from the other: straight until one is there, then straight until both are.
	var flown := minf(from.distance_to(to), at.distance_to(goal))
	var turn := from.move_toward(to, flown) - at.move_toward(goal, flown)
	var start := from - at
	var meeting := minf(Geometry3D.get_closest_point_to_segment(Vector3.ZERO, start, turn).length(),
			Geometry3D.get_closest_point_to_segment(Vector3.ZERO, turn, to - goal).length())
	# The one behind catches up as the first brakes: as if both got there together.
	meeting = minf(meeting, Geometry3D.get_closest_point_to_segment(Vector3.ZERO, start, to - goal).length())
	return minf(minf(1.0, by_ours / gap), minf(by_its / maxf(minf(gap, from.distance_to(goal) - 1.0), 1.0),
			meeting / maxf(minf(gap, start.length() - 1.0), 1.0)))


## Where [param ship] waits in hyperspace for the exit to [param destination]:
## EXIT_HOLD_DISTANCE from its beacon, off to the side of the beam. The gate's blue exit
## (JumpDrive.hyperspace_frame) opens on the beam over the beacon: a ship waiting on the
## beam was in its cone, pushed about, and destroyed as it closed. The exit it waits for
## opens at the beacon facing it, wherever it is. Vector3.INF without a beacon.
static func exit_hold(galaxy: Galaxy, destination: String, ship: Ship) -> Vector3:
	var beacon := beacon_place(galaxy, destination)
	if not beacon.is_finite():
		return Vector3.INF
	var ahead := galaxy.zones.get_system(destination).hyperspace_ahead
	var out := JumpDrive.upright_mouth(-ahead).x if ahead != Vector3.ZERO else ship.global_position - beacon
	if out.length_squared() < 1.0:
		out = ship.global_basis.z  # On the beacon itself: back the way it faces from.
	out = out.normalized()
	return free_spot(ship, beacon + out * EXIT_HOLD_DISTANCE, out)


## Sends [param character]'s AI pilot to [param gate]'s approach point, or a place
## beside it (free_spot), to hold there, moving with the gate.
static func fly_to_approach(character: Character, gate: SpaceObject) -> void:
	var axis := (gate.get_node("VortexMouth") as Node3D).global_basis.z
	var spot := free_spot(character.current_ship, approach_point(gate), axis)
	var route: Array[Vector3] = [PatrolRoute.anchor_frame(gate).affine_inverse() * spot]
	character.ai_pilot.follow(route, false, gate)
	character.ai_pilot.face(-axis)
	Log.log([character.name, " flying to ", gate.name, "'s approach point"], Log.MessageType.INFO)


## Whether [param character]'s ship is holding at [param gate]'s approach point (not
## just slow for a moment, turning back past it: too far off the axis to go in),
## slow relative to the gate, its nose to the mouth: the vortex is open for only 30 s.
static func settled(character: Character, gate: SpaceObject) -> bool:
	var ship := character.current_ship
	if ship == null or not character.ai_pilot.is_done() or not character.ai_pilot.is_facing(ship):
		return false
	return (ship.linear_velocity - gate_velocity(gate)).length() <= SETTLED_SPEED \
			and ship.global_position.distance_to(character.ai_pilot.current_target()) <= SETTLED_WITHIN


## [param gate]'s velocity: its rails', when it rides them (a kinematic body's
## own velocity lags a step), else its body's.
static func gate_velocity(gate: SpaceObject) -> Vector3:
	var rails := gate.get_component(OrbitRails) as OrbitRails
	if rails and rails.is_active():
		return rails.velocity()
	return gate.linear_velocity


## Server: [param ship] asks [param gate] to open at [param tick]. "" when it is
## opening or open (for this ship or another: either will do), else why not
## (recharging, or open for a ship coming out: ask again later).
static func request_jump(ship: Ship, gate: SpaceObject, tick: int) -> String:
	var drive := gate.get_component(JumpDrive) as JumpDrive
	if drive and drive.target == TimedEffect.Target.OPEN:
		return "open for a ship arriving" if drive.is_inbound() else ""
	var control := gate.get_component(JumpGateControl) as JumpGateControl
	if control == null:
		return "not a gate"
	var why := control.refusal_for(ship, tick)
	if why:
		return why
	control.request_from(ship, tick)
	return "" if drive and drive.target == TimedEffect.Target.OPEN else "it did not open"


## Whether [param gate]'s vortex is fully open at [param tick] (ships may go
## in); null when it is not opening at all (closed, or closing), or for a ship
## arriving: a blue exit takes nobody in, and a ship in it holds the gate open for good.
static func vortex_open(gate: SpaceObject, tick: int) -> Variant:
	var drive := gate.get_component(JumpDrive) as JumpDrive
	if drive == null or drive.target != TimedEffect.Target.OPEN or drive.is_inbound():
		return null
	var point := drive.jump_point()
	var timeline := point.get_component(VortexTimeline) as VortexTimeline if point else null
	return timeline != null and timeline.is_open(tick)


## Server: [param character] has reached its destination: its order is done.
static func complete(character: Character, galaxy: Galaxy, objective: Objective) -> void:
	galaxy.state.objectives.complete(objective.id)
	Log.log([character.name, " arrived: ", objective.description], Log.MessageType.INFO)


## The destination's beacon in hyperspace's watch (BeaconRoute: its gate opens
## for ships arriving there), or null (no such system, or it has no beacon).
## Server: a route knows its system only there.
static func beacon_route(galaxy: Galaxy, destination: String) -> BeaconRoute:
	var hyperspace := galaxy.zones.hyperspace() if galaxy else null
	if hyperspace == null:
		return null
	for route: BeaconRoute in galaxy.get_tree().get_nodes_in_group(BeaconRoute.GROUP):
		if route.object and route.object.get_viewport() == hyperspace and is_instance_valid(route.system) \
				and String(route.system.name) == destination and not route.object.is_queued_for_deletion():
			return route
	return null


## Where the destination's beacon is in hyperspace: its system's place from the
## star catalogue (public: any pilot may know it), or System.NO_HYPERSPACE_POINT.
static func beacon_place(galaxy: Galaxy, destination: String) -> Vector3:
	var system := galaxy.zones.get_system(destination) if galaxy else null
	return system.hyperspace_point if system else System.NO_HYPERSPACE_POINT


## The exit to [param destination] in hyperspace: the yellow entry at its
## beacon, made by its gate opening for a ship there (JumpDrive.is_inbound),
## until it has gone (it may be opening, open or closing: point_open), or null.
## Whoever it opened for, any ship may use it (owner, 2026-12-13).
static func exit_vortex(galaxy: Galaxy, destination: String) -> SpaceObject:
	var route := beacon_route(galaxy, destination)
	var gate := route.gate() if route else null
	var drive := gate.get_component(JumpDrive) as JumpDrive if gate else null
	if drive == null or not drive.is_inbound():
		return null
	return drive.exit_point()


## Whether the vortex at jump point [param point] is fully open at
## [param tick]; null when it is not opening at all (gone, or closing).
static func point_open(point: SpaceObject, tick: int) -> Variant:
	var timeline := point.get_component(VortexTimeline) as VortexTimeline if point else null
	if timeline == null or timeline.target != TimedEffect.Target.OPEN:
		return null
	return timeline.is_open(tick)
