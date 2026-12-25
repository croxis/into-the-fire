class_name AiPilot
extends RefCounted
## How an NPC flies (server only): it works out the helm throttles a pilot's
## controls would set, each tick (Character._apply_input, InputSource.AI). Fly
## to a point and hold there (fly_to), follow a route (follow), or hands off
## (stop). Every NPC character has one; it does nothing until given orders.
##
## Newtonian, like the players' ships: it chooses the velocity it wants (toward
## the target, no faster than it can still brake from, braking on its reverse
## thrusters alone), then points the nose at the velocity change it needs and
## lets each axis thrust toward it. Ships strafe weakly (a Starfury: 37.5 m/s²
## forward, 4.2 sideways), so the main engines do most of the work, as for a
## player. Each ship's accelerations come from its own thrusters.

## Within this distance of a point to hold, it counts as there.
const HOLD_RADIUS := 50.0
## A route's waypoints are passed within this distance, without stopping.
const PASS_RADIUS := 200.0
## Cruise speed, in m/s.
const CRUISE_SPEED := 250.0
## And while it hurries (a cargo shuttle running from a threat).
const HURRY_SPEED := 1000.0
## Share of the reverse thrust it plans its braking with.
const BRAKE_MARGIN := 0.8
## A ship without reverse thrust brakes with its main engines after a turn:
## it plans with this share of their acceleration.
const FLIP_BRAKE_SHARE := 0.5
## Turning about to brake (_steer_flip): how much longer it allows than the quickest turn,
## and how far over the speed its jets can stop from it still goes in on them.
const FLIP_TURN_ROOM := 1.4
const FLIP_JETS_OVER := 1.1
## Close in, it slows to this share of the remaining distance per second, so it
## settles on a point instead of circling it (the braking curve alone is too
## fast for a pilot that must turn first).
const APPROACH_RATE := 0.25
## Keeping station (keep_station): it closes this share of the distance per
## second, and takes this many seconds over a velocity difference.
const STATION_RATE := 0.05
const STATION_RESPONSE := 4.0
## Seconds to close a velocity difference at full thrust: smaller is snappier.
const RESPONSE := 0.25
## Rotation: throttle per radian of heading error, and per rad/s of spin.
const TURN_GAIN := 2.0
const SPIN_DAMPING := 1.0
## A ship slow to turn is damped more than SPIN_DAMPING, to this damping ratio
## (turn_gains): its nose settles on the aim instead of swinging across it.
const TURN_DAMPING_RATIO := 0.8
## Below this velocity change (m/s) it points at the target instead.
const SETTLE_SPEED := 5.0
## Docking: the approach point is this far out from a bay (m), along the line
## from the carrier's centre through it, and the last leg in is flown no faster
## than this relative to the carrier (m/s; DockingPolicy allows 30).
const DOCK_APPROACH := 500.0
const DOCK_SPEED := 15.0
## The last stretch to an approach point, or to a place to wait beside it (m): flown
## no faster than its weakest jets can stop it from. Further out it brakes as anywhere.
const DOCK_CAREFUL := 1000.0
## At the approach point it stops, and goes in once this slow (m/s).
const DOCK_LINED_UP := 5.0
## On the way in, how many times steeper than straight for the bay it closes on the
## centre line: on it well before the bay's edge (a trade station's bay leaves a cargo
## shuttle 6 m above and below).
const DOCK_LINE_GAIN := 3.0
## Docking without side jets (a Raider fighter), it turns its main engines on any drift
## over this (m/s), as nothing else stops it.
const DOCK_DRIFT := 1.0
## Waiting to dock (hold_off): ships hold on rings round the approach point,
## square to the way in, this many to a ring; the first ring's radius and how
## much wider each next one is (m).
const HOLD_RING_SHIPS := 8
const HOLD_RING := 250.0
const HOLD_RING_STEP := 100.0
## Within this distance of a point to hold it settles gently: nose on the
## target, small thrust (HOLD_RESPONSE seconds to close a velocity difference)
## instead of turning to chase each small change, which overshoots round a
## moving anchor.
const SETTLE_DISTANCE := 300.0
const HOLD_RESPONSE := 1.0
## A ship whose turn needs more damping than this (turn_gains) is slow to turn: a Starfury
## has 1, a loaded cargo shuttle 8. It keeps its heading over the last DOCK_CAREFUL metres.
const SLOW_TURN_DAMPING := 3.0
## Further out, how far off its way such a ship leans its nose to correct its drift (rad).
const SLOW_LEAN := 0.25
## Engaging (engage): the distance it keeps from its target, how fast it closes
## or opens it (share of the gap per second), the farthest it fires from, and
## how close to the target a bolt must pass, at the target's range, to fire.
## Placeholders for gun tuning (owner's): a Starfury bolt is half its damage at
## 1.5 km.
const STANDOFF := 800.0
const CLOSING_RATE := 0.5
const FIRE_RANGE := 2000.0
const FIRE_MISS := 15.0
## Engaging: the aim also corrects for how long it has been off (an integral of
## the aim error, per second, capped), cancelling a steady push that would
## hold it off target: the side thrusters matching the target's velocity also
## turn the ship a little (the Starfury's engines sit 1.3 m behind its centre). Only while
## less than AIM_INTEGRAL_WITHIN (rad) off: built up over the turn toward its target, it
## held a Raider fighter's nose 5 to 10 degrees wide for the next 20 s.
const AIM_INTEGRAL_GAIN := 2.0
const AIM_INTEGRAL_MAX := 0.25
const AIM_INTEGRAL_WITHIN := 0.2
## Threading a jump vortex's mouth (thread_vortex), in the vortex's frame
## (mouth at its origin, the cone along -Z), relative to the vortex. It goes in
## at ENTRY_SPEED once within LINED_UP of the axis and drifting off it slower
## than LINED_UP_DRIFT (from further out than STAGE, faster, slowing to
## ENTRY_SPEED by STAGE); until then it closes on the axis no nearer the mouth's
## plane than STAGE (it holds there if it gets that close first). Behind the
## plane it first moves out to ROUND_CLEARANCE beyond the rim, then forward.
## The safe window (VortexApproach.window) is about 1.2 km across a Starfury,
## so these leave room for a slow turn.
const ENTRY_SPEED := 150.0
const LINED_UP := 300.0
const LINED_UP_DRIFT := 15.0
const STAGE := 1500.0
const ROUND_CLEARANCE := 1000.0
## A gate closes its unused vortex, and that destroys a ship partway in: it goes in
## only if it can be through the mouth this long before (s).
const ENTRY_MARGIN := 3.0
## How far ahead VortexApproach.predict looks, besides the time to stop, s.
const VORTEX_LOOKAHEAD := 3.0
## Following a tachyon beam (follow_beam): the share of the zone's speed limit
## it cruises at, leaving room under the limit (which holds through the medium,
## Ship.medium_force) for the push back toward the beam; and that push, m/s at
## no signal, scaled by (1 - strength): 20 m/s 300 m off, 110 m/s 900 m off.
## Currents (60 m/s rms) are corrected by this feedback alone, no forecast.
const BEAM_SPEED_SHARE := 0.9
const BEAM_GAIN := 200.0

## Escorting (escort; owner, 2026-12-23: about 200 m off, further from a big ship):
## the room between hulls, m; how close it passes on the way to its place; the
## formation's fastest swing (rad/s: 16 m/s at 200 m) when the leader turns; and the
## leader's speed under which its way no longer says where the formation faces.
const FORMATION_GAP := 200.0
const FORMATION_PASS := 100.0
const FORMATION_SWING := 0.08
const FORMATION_SLOW := 10.0
## However hard its leader can brake, an escort plans its last stretch with this share of
## its own reverse thrust.
const FORMATION_BRAKE_LEAST := 0.25
## Keeping escorts apart (_apart): how far ahead it looks (s), the most it pushes (m/s).
const APART_LOOK := 5.0
const APART_PUSH := 60.0
## Going into a vortex off its axis (thread_vortex): no further from it than this share of
## its mouth's shorter half-width.
const LANE_SHARE := 0.6

## The waypoint being flown to (follow).
var waypoint_index := 0

var _route: Array[Vector3] = []
var _loop := false
var _anchor: WeakRef = null  # Route points are relative to it when set.
var _last_anchor_frame := Transform3D()
var _facing := Vector3.ZERO  # Holding: where its nose points (face), in the anchor's frame; zero: anywhere.
var _active := false
var _final_speed := 0.0  # Docking: the cap on the last leg; 0 for none.
var _steady_at := -10  # The last tick it turned to, or kept, the heading to hold at its point (face).
var _waiting := false  # Waiting to dock (hold_off): its last point is beside a station.
var _stopping := false  # Docking: at the approach point, stopping there before it goes in.
var _target: WeakRef = null  # Engaging: the ship it fights; its route waits.
var _fire := false  # Engaging: whether this tick's aim is good enough to fire.
var _aim_integral := Vector3.ZERO  # Engaging: aim error over time (ship-local turn axes).
var _vortex: WeakRef = null  # Threading: the jump point whose mouth it goes in by.
var _vortex_maker: WeakRef = null  # Threading: the gate (or ship) that opened it.
var _vortex_stage := Vector3.ZERO  # Threading: its STAGE point in the maker's anchor frame.
var _beam_to := Vector3.INF  # Following a beam: the beacon's place (finite while following).
var _beam_short := 0.0  # Following a beam: how far short of the beacon it stops.
var _keeping := false  # Keeping station at its one point (keep_station).
var _halting := false  # Braking to a stop (halt), then holding there.
var _leader: WeakRef = null  # Escorting: the ship it keeps its place beside (escort).
var _place := 0  # Escorting: which place (formation_offset).
var _beside: WeakRef = null  # Threading: the ship it goes in beside, or null.
var _lane := Vector2.INF  # Threading off the axis: where on the mouth; beside a ship, kept once that is through.
var _aside := Vector2.INF  # Threading beside a ship: its lane from that ship, across the mouth.
## On the route it has (until the next one), it flies up to HURRY_SPEED.
var hurries := false
var _clear_of: WeakRef = null  # On a route: the ship to keep clear of (keep_clear_of), or null.


## Fly to [param point] (system space) and hold there.
func fly_to(point: Vector3) -> void:
	follow([point], false)


## Fly to [param point] (system space) and stay there without turning, no
## faster than its weakest jets can stop it, against whatever carries it off
## (hyperspace's currents): a big ship others dock with (KeepOffBeacons), whose
## bay would swing about if its nose followed every correction. Slow over a
## distance (4 km in some 4 minutes). fly_to turns such a ship right about to
## brake (_steer_flip).
func keep_station(point: Vector3) -> void:
	follow([point], false)
	_keeping = true


## The point it keeps station at (keep_station), or Vector3.INF.
func station() -> Vector3:
	return _route[0] if _keeping and _active else Vector3.INF


## Come to a stop as quickly as it can (turned tail-first, braking on its main
## engines),
## relative to what "stopped" means where it is, then hold where it stopped:
## not turn back to where it was, which at hyperspace speeds is tens of km
## behind, nor plan a stop on reverse thrust alone, as a route does.
func halt() -> void:
	follow([], false)
	_halting = true
	_active = true


## Follow the tachyon beam to the beacon at [param beacon] (its place in the
## zone: the star catalogue's, which is public) and stop [param short] metres
## before it, holding there. It flies straight for the beacon at
## BEAM_SPEED_SHARE of the zone's speed limit, pushed sideways back toward the
## beam's middle by what the server measures for its own ship (Ship.beam: the
## weaker the signal, the harder), so currents that carry it off are undone;
## no beam it doesn't receive is read. Braking to stop short starts in time.
func follow_beam(beacon: Vector3, short: float) -> void:
	follow([], false)
	_beam_to = beacon
	_beam_short = short
	_active = true


## Whether it is following a beam (follow_beam).
func following_beam() -> bool:
	return _active and _beam_to.is_finite()


## Following a beam, the way it is told to fly it, from [param ship]; else zero.
func beam_way(ship: Ship) -> Vector3:
	return ship.global_position.direction_to(_beam_to) if following_beam() else Vector3.ZERO


## Whether it is following a beam to [param point] (follow_beam), not to
## somewhere else: a patrol's last turn leaves it holding on the beam there.
func following_beam_to(point: Vector3) -> bool:
	return following_beam() and _beam_to.distance_to(point) < 1.0


## Fly into [param carrier]'s bay [param lane] (the one its clearance names;
## null: the nearest to [param from]): to its approach point, then in slowly,
## matching the carrier's velocity; DockingPolicy takes the ship in once it is
## inside and slow. False when the carrier has no bay.
func dock(carrier: Ship, from: Vector3, lane: Area3D = null) -> bool:
	var way := approach_to(carrier, from, lane)
	if way.is_empty():
		return false
	var to_local := PatrolRoute.anchor_frame(carrier).affine_inverse()
	var route: Array[Vector3] = [to_local * way[0], to_local * way[1]]
	follow(route, false, carrier)
	_final_speed = DOCK_SPEED
	return true


## Whether it is docking (dock) and past the approach point, on the slow way in.
func is_going_in() -> bool:
	return _active and _final_speed > 0.0 and waypoint_index == _route.size() - 1


## Out of [param carrier]'s bay [param lane]: straight for its approach point,
## the way the ship was launched facing, so a long one doesn't turn inside. False
## when the bay has no way in.
func leave_bay(carrier: Ship, lane: Area3D) -> bool:
	var way := approach_to(carrier, lane.global_position, lane)
	if way.is_empty():
		return false
	var route: Array[Vector3] = [PatrolRoute.anchor_frame(carrier).affine_inverse() * way[0]]
	follow(route, false, carrier)
	return true


## On its way along the route it has (until the next one), keep clear of [param other],
## flying about here too, and of its escorts: an escort that waits for it.
func keep_clear_of(other: Ship) -> void:
	_clear_of = weakref(other) if other else null


## Waiting for a clearance: hold beside the approach point of [param carrier]'s
## bay nearest [param from], keeping station with the carrier, at spot
## [param slot] (DeckControl.hold_slot) of the rings round it: off the way in,
## so a cleared ship doesn't fly into those waiting. False when it has no bay.
func hold_off(carrier: Ship, from: Vector3, slot := 0) -> bool:
	var way := approach_to(carrier, from)
	if way.is_empty():
		return false
	var frame := PatrolRoute.anchor_frame(carrier).affine_inverse()
	var approach := frame * way[0]
	var inward := (frame * way[1] - approach).normalized()
	var side := inward.cross(Vector3.UP if absf(inward.y) < 0.9 else Vector3.RIGHT).normalized()
	@warning_ignore("integer_division")
	var ring := slot / HOLD_RING_SHIPS
	var spot := side.rotated(inward, TAU * (slot % HOLD_RING_SHIPS) / HOLD_RING_SHIPS) \
			* (HOLD_RING + HOLD_RING_STEP * ring)
	var route: Array[Vector3] = [approach + spot]
	follow(route, false, carrier)
	_waiting = true
	return true


## [approach point, bay middle] (system space) for [param carrier]'s bay nearest
## [param from] (bays: DockingPolicy.bays_of; only [param lane] when given), or
## [] when it has none. Approach points are Marker3Ds named
## Approach* in the bay's dock area, placed in the carrier's scene where a
## pilot really goes in (Babylon 5: out on +X; the Hyperion: both sides, +X and
## -X, of each of its three boxes). A marker belongs to the box nearest it; of
## the bay's own, the one on the pilot's side ([param from]) is used. Without
## one: DOCK_APPROACH out along the line from the carrier's centre through the
## bay, a guess that a hull can be in the way of.
static func approach_to(carrier: Ship, from: Vector3, lane: Area3D = null) -> Array[Vector3]:
	var best_area: Area3D = null
	var bay := Vector3.INF
	var areas: Array[Area3D] = []
	if lane:
		areas.append(lane)
	else:
		areas = DockingPolicy.bays_of(carrier)
	for area in areas:
		for p in boxes_of(area):
			if bay == Vector3.INF or p.distance_to(from) < bay.distance_to(from):
				bay = p
				best_area = area
	if best_area == null:
		return []
	var boxes := boxes_of(best_area)
	var approach := Vector3.INF
	for marker in best_area.find_children("Approach*", "Marker3D", true, false):
		var p: Vector3 = (marker as Marker3D).global_position
		var own_box := boxes[0]
		for b in boxes:
			if b.distance_to(p) < own_box.distance_to(p):
				own_box = b
		if not own_box.is_equal_approx(bay):
			continue
		if approach == Vector3.INF or p.distance_to(from) < approach.distance_to(from):
			approach = p
	if approach == Vector3.INF:
		var out := bay - carrier.global_position
		out = out.normalized() if out.length() > 1.0 else carrier.global_basis.y.normalized()
		approach = bay + out * DOCK_APPROACH
	return [approach, bay]


## Fly into the open vortex of jump point [param point] through its mouth,
## clear of its wall and rim (owner, 2026-12-05: NPCs too must avoid the
## walls): lined up on its axis first, then straight in; crossing the mouth
## starts the ship's entry ride (Ship.check_entry), which takes over. Each tick
## VortexApproach.predict checks the way it is going: a wall, or a crossing
## outside the safe window, and it stops going in (brakes back toward STAGE)
## and lines up again. It waits outside while the vortex is not fully open; if
## it closes and goes, the pilot holds where it would have waited (STAGE out on
## the axis), moving with the gate that made it, rather than coast on.
## Steering only: whether to go in, and when it is in, are the caller's.
## With [param beside], a ship going in too, it goes in at its place [param place] beside
## it (formation_offset) instead of on the axis, and never ahead of it. Without, one that
## waited in front of the mouth, off the axis (NpcTravel.free_spot), goes in straight ahead
## of its place there: ships that all closed on the axis met.
func thread_vortex(point: SpaceObject, beside: Ship = null, place := 0) -> void:
	var lane := _lane_ahead(point) if point and beside == null and has_route() else Vector2.INF
	follow([], false)
	_beside = weakref(beside) if beside else null
	_lane = lane
	_aside = Vector2.INF
	_place = place
	_vortex = weakref(point)
	var timeline := point.get_component(VortexTimeline) as VortexTimeline if point else null
	var maker := timeline.maker() if timeline else null
	# The exit's entry in hyperspace was made by a gate in another system: no
	# holding beside that gate (_hold_after_vortex holds where the ship is).
	if maker and System.find_for(maker) != System.find_for(point):
		maker = null
	_vortex_maker = weakref(maker) if maker else null
	if maker:
		_vortex_stage = PatrolRoute.anchor_frame(maker).affine_inverse() \
				* (point.global_transform.orthonormalized() * (Vector3(lane.x, lane.y, STAGE) \
				if lane.is_finite() else Vector3(0.0, 0.0, STAGE)))
	_active = point != null


## Where on [param point]'s mouth the place it flies to or waits at is straight in front
## of, well inside the mouth; INF (the axis) for a place that isn't in front of it.
func _lane_ahead(point: SpaceObject) -> Vector2:
	var hazard := point.get_component(VortexHazard) as VortexHazard
	var place := point.global_transform.orthonormalized().affine_inverse() * current_target()
	var across := Vector2(place.x, place.y)
	if hazard == null or place.z < STAGE \
			or across.length() > minf(hazard.mouth_width, hazard.mouth_height) * LANE_SHARE:
		return Vector2.INF
	return across


## Keep place [param place] (formation_offset) beside [param leader], a ship under
## way: to it at up to CRUISE_SPEED faster than the leader, round the leader if it is
## in between, then along with it, nose the way it goes. The leader gone (or in another
## system), it only stops. Steering only: when to be there is the trees'.
func escort(leader: Ship, place: int) -> void:
	follow([], false)
	_leader = weakref(leader)
	_place = place
	_active = true


## The ship it is escorting (escort), or null.
func escorting() -> Ship:
	var l: Ship = _leader.get_ref() if _leader else null
	return l if l and l.is_inside_tree() and not l.is_queued_for_deletion() else null


## Its place beside the ship it escorts.
func escort_place() -> int:
	return _place


## The jump point it is threading (thread_vortex), or null.
func threading() -> SpaceObject:
	var p: SpaceObject = _vortex.get_ref() if _vortex else null
	return p if p and p.is_inside_tree() and not p.is_queued_for_deletion() else null


## The jump point it goes into beside another ship (thread_vortex), that one through or
## not; null when it threads none, or alone.
func threading_beside() -> SpaceObject:
	return threading() if _beside else null


## Fly [param route] (system space, or relative to [param anchor] when given:
## PatrolRoute.from_anchor), passing each waypoint; round again when
## [param loop], else hold at the last.
func follow(route: Array[Vector3], loop: bool, anchor: Node3D = null) -> void:
	_vortex = null
	_vortex_maker = null
	_beam_to = Vector3.INF
	_halting = false
	_keeping = false
	_leader = null
	_beside = null
	_clear_of = null
	_route = route.duplicate()
	_loop = loop
	_final_speed = 0.0
	_waiting = false
	hurries = false
	_stopping = false
	_anchor = weakref(anchor) if anchor else null
	if anchor:
		_last_anchor_frame = PatrolRoute.anchor_frame(anchor)
	_facing = Vector3.ZERO
	_arrived_at_last = false
	_look_in = 0  # A new way: look at once for hulls in it.
	waypoint_index = 0
	_active = not _route.is_empty()


## Where it holds at the end of its route, keep its nose along [param direction] (system
## space, turning with its anchor): a heavy ship then needs no turn before it goes on.
## A ship without jets on every side (a Raider fighter) does so once at rest, and turns
## away again when it drifts.
func face(direction: Vector3) -> void:
	current_target()  # The anchor's frame as it is now.
	_facing = (_last_anchor_frame.basis.inverse() if _anchor else Basis()) * direction.normalized()


## Whether [param ship]'s nose is where face wants it, within about 10 degrees; true
## when nothing is wanted.
func is_facing(ship: Ship) -> bool:
	var way := _nose_way(ship)
	return way == Vector3.ZERO or -ship.global_basis.z.normalized().dot(way) > 0.985


func _nose_way(ship: Ship) -> Vector3:
	if _facing == Vector3.ZERO:
		return Vector3.ZERO
	return (_last_anchor_frame.basis if _anchor else Basis()) * _facing


## Whether a ship with accelerations [param a] can stop whichever way it points: it has side
## jets and reverse thrust, so it needn't turn to stay in place.
static func _stops_any_way(a: Dictionary) -> bool:
	return minf(a.lateral, a.vertical) > 0.0 and a.reverse >= a.forward * HelmCapability.FLIP_SHARE


## Hands off: no orders.
func stop() -> void:
	_active = false
	_vortex = null
	_vortex_maker = null
	_beam_to = Vector3.INF
	_halting = false
	_keeping = false
	_leader = null
	_route.clear()


func has_orders() -> bool:
	return _active


## Whether it flies to a point (current_target): not while it threads a vortex, follows
## a beam or keeps formation.
func has_route() -> bool:
	return not _route.is_empty()


## True once a route that doesn't loop has reached its last waypoint (it then
## holds there).
func is_done() -> bool:
	return _active and not _loop and waypoint_index == _route.size() - 1 \
			and _arrived_at_last


var _arrived_at_last := false

## How often a pilot looks for a big hull in its way, in ticks (half a second).
const LOOK_TICKS := 30
var _way_round := {}  # HullAvoidance.way_round's last answer.
var _look_in := 0  # Ticks until it looks again.


## Where to head to get past a big hull or a vortex in the way to [param target], or
## Vector3.INF when the way is clear. Looked for every LOOK_TICKS; the corner
## is kept in the hull's frame and moves with it. [param line_only]: the line
## there is enough, with no room beside it (a fight: it can shoot along it).
func _detour(ship: Ship, target: Vector3, line_only := false) -> Vector3:
	_look_in -= 1
	if _look_in <= 0:
		_look_in = LOOK_TICKS
		var system := System.find_for(ship)
		_way_round = system.hull_avoidance.way_round(ship, target, line_only) if system else {}
	if _way_round.is_empty() or not is_instance_valid(_way_round.hull):
		return Vector3.INF
	var hull: SpaceObject = _way_round.hull
	if not hull.is_inside_tree() or System.find_for(hull) != System.find_for(ship):
		return Vector3.INF  # It left, or the pilot did.
	return hull.global_transform * (_way_round.corner as Vector3)


## The change of velocity that keeps [param ship] from drifting into a vortex, or
## Vector3.INF when it isn't: the way round (_detour) says where to head, but not
## that its speed won't carry it in first. Not asked when threading one.
func _out_of_vortices(ship: Ship) -> Vector3:
	var system := System.find_for(ship)
	if system == null:
		return Vector3.INF
	for hazard in system.hull_avoidance.vortices():
		var frame := hazard.object.global_transform.orthonormalized()
		var moving := OrbitRails.velocity_of(hazard.object, NetworkTime.tick)
		var a := accelerations(ship)
		var brake: float = maxf(a.reverse, a.forward * FLIP_BRAKE_SHARE) * BRAKE_MARGIN
		var relative := frame.basis.inverse() * (ship.linear_velocity - moving)
		var wanted := VortexAvoidance.keep_out(hazard, frame.affine_inverse() * ship.global_position,
				relative, ship.visual_radius(), brake)
		if wanted.is_finite():
			return frame.basis * (wanted - relative)
	return Vector3.INF


## What it holds still against, flying [param ship]: its anchor's velocity
## (a carrier under way, or Babylon 5 on rails: motion_velocity, since a
## kinematic body's own reads zero), else what "stopped" means where the ship
## is (Ship.reference_velocity; star systems step 4).
func _anchor_velocity(ship: Ship) -> Vector3:
	var anchor: Object = _anchor.get_ref() if _anchor else null
	var body := anchor as RigidBody3D
	if body and body.is_inside_tree():
		if body is Ship:
			return (body as Ship).motion_velocity()
		# A gate on rails (NpcTravel's approach point): its rails' velocity, as
		# Ship.motion_velocity; a kinematic body's own lags a step.
		return NpcTravel.gate_velocity(body) if body is SpaceObject else body.linear_velocity
	return ship.reference_velocity() if ship else Vector3.ZERO


## Where it is flying to now, in system space.
func current_target() -> Vector3:
	if _route.is_empty():
		return Vector3.ZERO
	var anchor: Node3D = _anchor.get_ref() if _anchor else null
	if anchor and anchor.is_inside_tree():
		_last_anchor_frame = PatrolRoute.anchor_frame(anchor)
	if _anchor:
		return _last_anchor_frame * _route[waypoint_index]
	return _route[waypoint_index]


## Fight [param target]: keep STANDOFF from it, nose on where its bolts will
## meet it, and fire when they would hit (wants_fire). Its route, if any, waits
## until it disengages or the target is gone.
func engage(target: Ship) -> void:
	_look_in = 0
	_target = weakref(target)
	_aim_integral = Vector3.ZERO


## Stop fighting: back to its route, if any.
func disengage() -> void:
	if _target:
		_look_in = 0  # Back to its route: look again.
	_target = null
	_fire = false
	_aim_integral = Vector3.ZERO


## The ship it is fighting, or null (none, or destroyed).
func engaged_target() -> Ship:
	var t: Ship = _target.get_ref() if _target else null
	return t if t and t.is_inside_tree() and not t.is_queued_for_deletion() else null


## Whether it was given a target and hasn't disengaged (the target may since
## have been destroyed: engaged_target is then null).
func is_engaging() -> bool:
	return _target != null


## Whether it wants to pull the trigger this tick (set by steer while engaging).
func wants_fire() -> bool:
	return _fire


## [throttle, rotation throttle] for [param ship] this tick: what a pilot's
## controls would set at its helm. Zero without orders.
func steer(ship: Ship) -> Array[Vector3]:
	_fire = false
	var target_ship := engaged_target() if ship else null
	if ship and (target_ship or (_vortex == null and not _beam_to.is_finite())):
		var change := _out_of_vortices(ship)
		if change.is_finite():
			var turned := ship.global_basis.orthonormalized().transposed()
			return [_throttle(turned * change, accelerations(ship), RESPONSE), _turn(ship, turned, change, change)]
	if target_ship:
		# A hull between them: no shot through it, so round it first.
		var past := _detour(ship, target_ship.global_position, true)
		# Told to wait beside a vortex its enemy is in or close to: in range, it fights from there.
		var in_range: bool = _way_round.get("stop", false) and ship.global_position.distance_to(
				target_ship.global_position) < FIRE_RANGE + reach_of(target_ship)
		return _steer_round(ship, past) if past.is_finite() and not in_range else _steer_engaging(ship, target_ship)
	if not _active or ship == null:
		return [Vector3.ZERO, Vector3.ZERO]
	if _vortex:
		var point := threading()
		if point == null:
			_hold_after_vortex(ship)  # Closed and gone: no coasting on.
			return steer(ship)
		return _steer_threading(ship, point)
	if _beam_to.is_finite():
		return _steer_beam(ship)
	if _leader:
		return _steer_formation(ship)
	if _halting:
		var change := ship.reference_velocity() - ship.linear_velocity
		if change.length() < SETTLE_SPEED:
			fly_to(ship.global_position)  # Stopped: hold here.
			return steer(ship)
		var to_local := ship.global_basis.orthonormalized().transposed()
		return [_throttle(to_local * change, accelerations(ship), RESPONSE), _turn(ship, to_local, change, change)]
	var target := current_target()
	var last := waypoint_index == _route.size() - 1
	var holding := last and not _loop
	var to_target := target - ship.global_position
	if _keeping:
		return _steer_station(ship, to_target)
	var distance := to_target.length()
	# Next waypoint once this one is passed; a docking approach point only once
	# stopped there (_steer_stop), ready for the way in.
	var relative_speed := (ship.linear_velocity - _anchor_velocity(ship)).length()
	# A waiting ship is cleared from beside the approach point: it goes to the
	# point itself first, not slantwise to the bay from PASS_RADIUS away.
	var docking_approach := _final_speed > 0.0 and waypoint_index == _route.size() - 2
	if docking_approach and distance < HOLD_RADIUS:
		_stopping = true
	if _stopping and docking_approach and relative_speed > DOCK_LINED_UP:
		return _steer_stop(ship)
	var passed := _stopping if docking_approach else distance < PASS_RADIUS
	if passed and not holding:
		waypoint_index = (waypoint_index + 1) % _route.size()
		target = current_target()
		to_target = target - ship.global_position
		distance = to_target.length()
		last = waypoint_index == _route.size() - 1
		holding = last and not _loop
		docking_approach = _final_speed > 0.0 and waypoint_index == _route.size() - 2
		_look_in = 0  # Another way to fly: look again.
	if holding and distance < HOLD_RADIUS:
		_arrived_at_last = true
	if last and _final_speed > 0.0:
		return _steer_in(ship, to_target)
	# A station or capital ship in the way: round it first.
	var detour := _detour(ship, target)
	if detour.is_finite():
		return _steer_round(ship, detour)
	var a := accelerations(ship)
	if holding and not _waiting and not _stops_any_way(a):
		return _steer_flip(ship, to_target, a)
	# The speed it can still brake from (to a stop when holding, to half cruise
	# when passing through).
	# Docking, it stops at the approach point, then goes in: passing it at speed, a ship
	# that turns slowly or has weak side jets circled it for good.
	var end_speed := 0.0 if holding or docking_approach else CRUISE_SPEED * 0.5
	# No reverse thrust (the Hyperion): it brakes by turning its main engines
	# into its motion (the nose follows the velocity change), slower for the turn.
	var reverse: float = a.reverse
	if reverse < a.forward * HelmCapability.FLIP_SHARE:
		reverse = a.forward * FLIP_BRAKE_SHARE
	var brake: float = reverse * BRAKE_MARGIN
	# Holding, it stops a little short rather than overshoot.
	var short := HOLD_RADIUS * 0.5 if holding else 0.0
	var reach := maxf(distance - short, 0.0)
	var cruise := HURRY_SPEED if hurries else CRUISE_SPEED
	var speed := minf(cruise, sqrt(end_speed * end_speed + 2.0 * brake * reach))
	# Slow to turn, or told where to point: it can't count on its engines to stop it there.
	var slow_to_turn: bool = turn_gains(ship).damping.x > SLOW_TURN_DAMPING
	var careful := holding and _stops_any_way(a) and (slow_to_turn or _facing != Vector3.ZERO)
	if docking_approach or _waiting:
		speed = minf(cruise, near_station_speed(reach, brake, a))
	elif careful and distance > 0.01:
		speed = minf(speed, _careful_speed(reach, brake, _brake_along(ship, to_target / distance, a)))
	if holding or docking_approach:
		speed = minf(speed, distance * APPROACH_RATE)
	var wanted := to_target.normalized() * speed if distance > 0.01 else Vector3.ZERO
	# Relative to a moving anchor (a carrier under way): it keeps up with it.
	wanted += _anchor_velocity(ship)
	var other: Ship = _clear_of.get_ref() if _clear_of else null
	if other and System.find_for(other) == System.find_for(ship):
		wanted += _apart(ship, other, wanted, true)
	var change := wanted - ship.linear_velocity
	var to_local := ship.global_basis.orthonormalized().transposed()
	var settling := holding and distance < SETTLE_DISTANCE
	var response := HOLD_RESPONSE if settling else RESPONSE
	# It keeps the heading it has, or the one wanted: turning a heavy ship to the point as it
	# passed by swung its engines about, and it circled.
	if careful and distance < (DOCK_CAREFUL if slow_to_turn else SETTLE_DISTANCE):
		_steady_at = NetworkTime.tick
		var nose := _nose_way(ship)
		return [_throttle(to_local * change, a, response), _turn(ship, to_local, Vector3.ZERO, nose)]
	var aim := to_target if settling else change
	if holding and slow_to_turn and _stops_any_way(a) and not settling and change.length() > SETTLE_SPEED:
		# Nose on its way, leaning a little to what is across it: it speeds up and brakes along
		# that. Turned to the change itself, a freighter done speeding up swung side-on to the
		# last of its drift, had no brakes, and passed its point by 2 km (2026-12-24).
		var way := to_target / distance
		aim = _lean(way, change if change.dot(way) >= 0.0 else -change)
		return [_aligned_throttle(ship, change, aim, a), _turn(ship, to_local, aim * CRUISE_SPEED, to_target)]
	return [_throttle(to_local * change, a, response), _turn(ship, to_local, aim, to_target)]


## Flying to a point to hold, for a ship that must turn its main engines on its motion to
## stop (a Hyperion, a Raider): it turns in time, burns only once it points the right way,
## and does the last of it on its jets, if it has them all round, turning only to where face
## wants its nose. Without them (a Raider fighter) it comes in slowly enough to turn about on
## the way, and faces there once at rest. Flown
## as a ship that brakes at once, a Hyperion passed its point at speed and came back round
## for good, 10 km out: it takes a minute to turn about (2026-12-24).
func _steer_flip(ship: Ship, to_target: Vector3, a: Dictionary) -> Array[Vector3]:
	var to_local := ship.global_basis.orthonormalized().transposed()
	var distance := to_target.length()
	var way := to_target / distance if distance > 0.01 else Vector3.ZERO
	var anchor := _anchor_velocity(ship)
	var moving := ship.linear_velocity - anchor
	var jets := minf(a.reverse, minf(a.lateral, a.vertical)) * BRAKE_MARGIN
	var brake: float = a.forward * FLIP_BRAKE_SHARE
	var reach := maxf(distance - HOLD_RADIUS * 0.5, 0.0)
	var other: Ship = _clear_of.get_ref() if _clear_of else null
	var apart := Vector3.ZERO
	if jets > 0.0:
		var slow := minf(sqrt(2.0 * jets * reach), distance * APPROACH_RATE)
		if distance < DOCK_CAREFUL and moving.length() < sqrt(2.0 * jets * distance) * FLIP_JETS_OVER + SETTLE_SPEED:
			if other and System.find_for(other) == System.find_for(ship):
				apart = _apart(ship, other, way * slow + anchor, true)
			_steady_at = NetworkTime.tick
			var nose := _nose_way(ship)  # Its jets hold it whichever way it turns.
			return [_throttle(to_local * (way * slow + apart - moving), a, HOLD_RESPONSE),
					_turn(ship, to_local, Vector3.ZERO, nose)]
	# The speed it can still stop from once turned, and whether it must turn for that now. It
	# always allows for turning right about: counting only the turn still to do, it found it
	# had time to spare once turned, and swung round again to speed up.
	var last := jets if jets > 0.0 else brake
	var speed := minf(CRUISE_SPEED, _careful_speed(reach, brake, last))
	if jets <= 0.0:
		# Nothing but its turned engines stops it: no faster than it can turn about in the
		# way left. A Raider with a strong engine passed its point for good otherwise.
		speed = minf(speed, reach / _turn_about_seconds(ship))
	var closing := moving.dot(way)
	var retro := closing > SETTLE_SPEED \
			and closing > _careful_speed(maxf(reach - closing * _turn_about_seconds(ship), 0.0), brake, last)
	if retro:
		speed = minf(speed, closing)  # Turning to brake: no more speed.
	if other and System.find_for(other) == System.find_for(ship):
		apart = _apart(ship, other, way * speed + anchor, true)
	var change := way * speed + apart - moving
	var drift := SETTLE_SPEED if jets > 0.0 else DOCK_DRIFT
	var aim := change if change.length() > drift else to_target
	if retro and (jets > 0.0 or change.length() <= drift):
		aim = -moving  # What little is across its way its side jets see to.
	if distance < HOLD_RADIUS and moving.length() <= drift:
		# There, at rest: it points where face wants it, if anywhere.
		_steady_at = NetworkTime.tick
		return [_throttle(to_local * (apart - moving), a, HOLD_RESPONSE),
				_turn(ship, to_local, Vector3.ZERO, _nose_way(ship))]
	return [_aligned_throttle(ship, change, aim, a), _turn(ship, to_local, aim, aim)]


## About how long [param ship]'s pilot takes to turn right about and stop turning (s): from
## its jets' turning acceleration, back out of the damping it was given (turn_gains), with
## room for a turn that isn't flat out.
static func _turn_about_seconds(ship: Ship) -> float:
	var damping: Vector3 = turn_gains(ship).damping
	var rate := 2.0 * TURN_DAMPING_RATIO / maxf(damping.x, damping.y)
	return FLIP_TURN_ROOM * 2.0 * sqrt(PI / TURN_GAIN) / rate


## The direction from [param way] (a unit vector) toward [param aim], no more than SLOW_LEAN off it.
static func _lean(way: Vector3, aim: Vector3) -> Vector3:
	var off := way.angle_to(aim)
	var axis := way.cross(aim)
	if off <= SLOW_LEAN or axis.length_squared() < 0.000001:
		return aim.normalized() if off <= SLOW_LEAN else way
	return way.rotated(axis.normalized(), SLOW_LEAN)


## _throttle toward [param change] (system space), its engines along its nose only once it
## is within FLIP_ALIGNED of [param along], the way they should push: burning while it still turned, a
## heavy ship pushed itself off its way faster than its side jets could undo.
static func _aligned_throttle(ship: Ship, change: Vector3, along: Vector3, a: Dictionary) -> Vector3:
	var throttle := _throttle(ship.global_basis.orthonormalized().transposed() * change, a, RESPONSE)
	var off := along.angle_to(-ship.global_basis.z)
	if along != Vector3.ZERO and minf(off, PI - off) > HelmCapability.FLIP_ALIGNED:
		throttle.z = 0.0
	return throttle


## Docking: stop at the approach point, wherever near it that is, nose the way in when
## slow. Not back onto the point: a ship that turns slowly swung to and fro across it.
func _steer_stop(ship: Ship) -> Array[Vector3]:
	var change := _anchor_velocity(ship) - ship.linear_velocity
	var to_local := ship.global_basis.orthonormalized().transposed()
	return [_throttle(to_local * change, accelerations(ship)), _turn(ship, to_local, change, _way_in())]


## Docking: from the approach point into the bay, [param to_bay] away, slowly, along the
## centre line. All the way in: Babylon 5's bay is only 2.8 m deep along the way.
func _steer_in(ship: Ship, to_bay: Vector3) -> Array[Vector3]:
	var a := accelerations(ship)
	var inward := _way_in()
	var along := to_bay.dot(inward)
	var to_line := to_bay - inward * along
	var speed := minf(_final_speed, to_bay.length() * APPROACH_RATE)
	var sideways := (to_line * DOCK_LINE_GAIN * speed / maxf(absf(along), 1.0)).limit_length(speed)
	var wanted := inward * speed * signf(along) + sideways + _anchor_velocity(ship)
	var change := wanted - ship.linear_velocity
	var to_local := ship.global_basis.orthonormalized().transposed()
	# Nose the way in, its jets correct the rest. Without side jets it has to turn its main
	# engines on even a small drift.
	var aim := inward
	if minf(a.lateral, a.vertical) <= 0.0 and change.length() > DOCK_DRIFT:
		aim = change
	return [_throttle(to_local * change, a, HOLD_RESPONSE), _turn(ship, to_local, Vector3.ZERO, aim)]


## Docking (dock): the direction from the approach point to the bay, system space.
func _way_in() -> Vector3:
	var frame := _last_anchor_frame.basis if _anchor else Basis()
	return (frame * (_route[-1] - _route[-2])).normalized()


## The speed to fly at [param distance] from a point close to a station, to stop there:
## over the last DOCK_CAREFUL metres, what its weakest jets can brake from; before that,
## braking at [param brake] down to it. On its brakes alone a cargo shuttle came in too
## fast to bend its way, and slid past into the station's ring. Waiting and docking share
## this, or a ship cleared on its way in would find itself far too fast. Jets it doesn't
## have don't count: a Raider fighter has none to its sides, and would creep in.
static func near_station_speed(distance: float, brake: float, a: Dictionary) -> float:
	var weakest := brake
	for jets: float in [a.lateral, a.vertical]:
		if jets > 0.0:
			weakest = minf(weakest, jets * BRAKE_MARGIN)
	return _careful_speed(distance, brake, weakest)


## The speed to stop from in [param distance], braking at [param brake] down to the last
## DOCK_CAREFUL metres and at [param last] over those.
static func _careful_speed(distance: float, brake: float, last: float) -> float:
	var careful := minf(distance, DOCK_CAREFUL)
	return sqrt(2.0 * last * careful + 2.0 * brake * (distance - careful))


## The deceleration [param ship] plans with, moving along [param way] (a unit vector) to a
## point it holds: its engines' with its nose along it, only its side jets' across it, both
## as its nose is now and as face wants it there. Planning with its engines whatever its
## heading, a loaded cargo shuttle beside its point circled it for good at 50 m/s: its jets
## have a tenth of their push (2026-12-24). For a ship that _stops_any_way.
func _brake_along(ship: Ship, way: Vector3, a: Dictionary) -> float:
	var noses: Array[Vector3] = [-ship.global_basis.z.normalized()]
	var wanted := _nose_way(ship)
	if wanted != Vector3.ZERO:
		noses.append(wanted)
	var jets := minf(a.lateral, a.vertical)
	var least: float = maxf(a.reverse, a.forward)
	for nose in noses:
		var along := nose.dot(way)
		var across := sqrt(maxf(0.0, 1.0 - along * along))
		var engines: float = a.reverse if along > 0.0 else a.forward  # Backing in, the main ones brake.
		if absf(along) > 0.01:
			least = minf(least, engines / absf(along))
		if across > 0.01:
			least = minf(least, jets / across)
	return least * BRAKE_MARGIN


## Keeping station: the velocity that closes [param to_point]
## without overshooting on its jets, and no turn but to stop turning.
func _steer_station(ship: Ship, to_point: Vector3) -> Array[Vector3]:
	var a := accelerations(ship)
	var jets := minf(a.reverse, minf(a.lateral, a.vertical)) * BRAKE_MARGIN
	var distance := to_point.length()
	var speed := minf(sqrt(2.0 * jets * distance), distance * STATION_RATE)
	var wanted := to_point / maxf(distance, 0.01) * speed + _anchor_velocity(ship)
	var to_local := ship.global_basis.orthonormalized().transposed()
	var damping := -ship.local_angular_velocity * (turn_gains(ship).damping as Vector3)
	return [_throttle(to_local * (wanted - ship.linear_velocity), a, STATION_RESPONSE),
			damping.clamp(-Vector3.ONE, Vector3.ONE)]


## Round the hull in its way (_detour): to the corner [param detour] without
## stopping there (unless told to wait there), keeping up with the hull.
func _steer_round(ship: Ship, detour: Vector3) -> Array[Vector3]:
	var a := accelerations(ship)
	var to_corner := detour - ship.global_position
	var distance := to_corner.length()
	var reverse: float = a.reverse if a.reverse >= a.forward * HelmCapability.FLIP_SHARE \
			else a.forward * FLIP_BRAKE_SHARE
	var end_speed := CRUISE_SPEED * 0.5
	var cruise := HURRY_SPEED if hurries else CRUISE_SPEED
	var speed := minf(cruise, sqrt(end_speed * end_speed + 2.0 * reverse * BRAKE_MARGIN * distance))
	if _way_round.get("stop", false):
		speed = _closing_speed(distance, reverse * BRAKE_MARGIN)
	var hull: SpaceObject = _way_round.hull
	var hull_velocity := (hull as Ship).motion_velocity() if hull is Ship \
			else OrbitRails.velocity_of(hull, NetworkTime.tick)
	var wanted := hull_velocity + to_corner / maxf(distance, 0.01) * speed
	var change := wanted - ship.linear_velocity
	var to_local := ship.global_basis.orthonormalized().transposed()
	return [_throttle(to_local * change, a, RESPONSE), _turn(ship, to_local, change, to_corner)]


## Stop threading the vortex without coasting on into it: hold at its STAGE
## point, moving with the gate that made it (or, that gone, where
## [param ship] is). Nothing to do when not threading.
func stop_threading(ship: Ship) -> void:
	if _vortex and ship:
		_hold_after_vortex(ship)


## The vortex it was threading has gone: hold at its STAGE point, moving with
## the gate that made it, or, that gone too, where [param ship] is.
func _hold_after_vortex(ship: Ship) -> void:
	var maker: Node3D = _vortex_maker.get_ref() if _vortex_maker else null
	if maker and maker.is_inside_tree() and not maker.is_queued_for_deletion():
		var route: Array[Vector3] = [_vortex_stage]
		follow(route, false, maker)
	else:
		fly_to(ship.global_position)


## Where [param ship]'s place beside its leader is now (escort), system space.
func formation_place(ship: Ship) -> Vector3:
	var leader := escorting()
	if leader == null:
		return ship.global_position
	return leader.global_position + formation_frame(leader) * _offset_beside(ship, leader)


## formation_offset of [param ship]'s place beside [param leader], the sides swapped when
## the first of its escorts to ask was on the other one: out of a vortex the formation's
## frame is new, and they would cross over.
func _offset_beside(ship: Ship, leader: Ship) -> Vector3:
	var offset := formation_offset(_place, leader.visual_radius() + ship.visual_radius())
	if not leader.has_meta(&"formation_swapped"):
		var side := (formation_frame(leader).inverse() * (ship.global_position - leader.global_position)).x
		leader.set_meta(&"formation_swapped", side * offset.x < 0.0)
	if leader.get_meta(&"formation_swapped"):
		offset.x = -offset.x
	return offset


## The push (m/s) that keeps [param ship], wanting to move at [param wanted], apart from
## the other escorts of [param leader], and with [param from_leader] from that one too:
## away from one it would pass closer than FORMATION_PASS between hulls in the next
## APART_LOOK seconds.
func _apart(ship: Ship, leader: Ship, wanted: Vector3, from_leader := false) -> Vector3:
	var escorts: Dictionary = leader.get_meta(&"escorts", {})
	escorts[ship.ship_id] = weakref(ship)
	leader.set_meta(&"escorts", escorts)
	var push := Vector3.ZERO
	var others: Array = escorts.values()
	if from_leader:
		others.append(weakref(leader))
	for other: WeakRef in others:
		var fellow: Ship = other.get_ref()
		if fellow == null or fellow == ship or not fellow.is_inside_tree() \
				or System.find_for(fellow) != System.find_for(ship):
			continue
		var from := ship.global_position - fellow.global_position
		var closing := wanted - fellow.linear_velocity
		var t := clampf(-from.dot(closing) / maxf(closing.length_squared(), 0.01), 0.0, APART_LOOK)
		var clear := ship.visual_radius() + fellow.visual_radius() + FORMATION_PASS
		var nearest := from + closing * t
		if nearest.length() >= clear:
			continue
		var way := nearest.normalized()
		if nearest.length() < 1.0:  # Dead ahead: each to its own right.
			way = closing.cross(Vector3.UP).normalized() if absf(closing.normalized().y) < 0.9 else Vector3.RIGHT
		push += way * APART_PUSH * (1.0 - nearest.length() / clear)
	return push


## Escorting (escort): the leader's velocity, and toward its place on top.
func _steer_formation(ship: Ship) -> Array[Vector3]:
	var a := accelerations(ship)
	var to_local := ship.global_basis.orthonormalized().transposed()
	var leader := escorting()
	if leader == null or System.find_for(leader) != System.find_for(ship):
		var stopping := ship.reference_velocity() - ship.linear_velocity
		return [_throttle(to_local * stopping, a), _turn(ship, to_local, stopping, Vector3.ZERO)]
	var place := formation_place(ship)
	var detour := _detour(ship, place)
	if detour.is_finite():
		return _steer_round(ship, detour)
	var from := ship.global_position - leader.global_position
	var to := place - leader.global_position
	var by := way_past(from, to, leader.visual_radius() + ship.visual_radius() + FORMATION_PASS)
	var distance := from.distance_to(by) + by.distance_to(to)
	var reverse: float = a.reverse if a.reverse >= a.forward * HelmCapability.FLIP_SHARE \
			else a.forward * FLIP_BRAKE_SHARE
	# Its leader may brake at any moment (a charge that waits for it): an escort closing at
	# 200 m/s that didn't allow for it, close in, overshot its place, 54 m from the shuttle.
	var its := accelerations(leader)
	var its_brake := maxf(its.reverse, its.forward * FLIP_BRAKE_SHARE)
	var spare := maxf(reverse * BRAKE_MARGIN - its_brake, reverse * FORMATION_BRAKE_LEAST)
	var wanted := leader.motion_velocity() + formation_spin(leader).cross(to) \
			+ (by - from).normalized() * minf(
					_closing_speed(distance, reverse * BRAKE_MARGIN),
					_careful_speed(distance, reverse * BRAKE_MARGIN, spare))
	wanted += _apart(ship, leader, wanted, true)
	var change := wanted - ship.linear_velocity
	# In place: nose the way the leader goes, corrections on its jets.
	var settled := distance < SETTLE_DISTANCE and change.length() < SETTLE_SPEED * 4.0
	var aim := -formation_frame(leader).z if settled else change
	return [_throttle(to_local * change, a, HOLD_RESPONSE if settled else RESPONSE), _turn(ship, to_local, aim, aim)]


## Place [param place] of a formation, from its leader, in the formation's frame
## (leader's way -Z): 0 to one side and slightly behind, 1 to the other, then a row
## further out, and so on. [param radii]: the leader's and the escort's size together, m.
static func formation_offset(place: int, radii: float) -> Vector3:
	var side := 1.0 if place % 2 == 0 else -1.0
	@warning_ignore("integer_division")
	var row := 1 + place / 2
	return Vector3(side, 0.0, 0.25).normalized() * (FORMATION_GAP + radii) * row


## Which way [param leader]'s formation faces: the way it flies, not its nose (which
## it turns about to brake), level with the system, swinging round no faster than
## FORMATION_SWING; as it was when it (nearly) stops, or, held facing a way by its NPC
## pilot (face: before a vortex), that way, from when it turns to it on its way in: left
## until it stopped, its escorts were still ahead and astern when the gate opened. Kept on
## the leader, one for all its escorts, or two that joined at different times could want
## the same side.
static func formation_frame(leader: Ship) -> Basis:
	var tick := NetworkTime.tick
	var kept: Dictionary = leader.get_meta(&"formation", {})
	if kept.get("tick", -1) == tick:
		return kept.basis
	var way := leader.motion_velocity() - leader.reference_velocity()
	var basis: Basis = kept.get("basis", Basis())
	var before := basis
	var facing := _holds_facing(leader)
	var moving := way.length() > FORMATION_SLOW and facing == Vector3.ZERO
	if moving or facing != Vector3.ZERO or kept.is_empty():
		var ahead := way.normalized() if moving else facing if facing != Vector3.ZERO \
				else -leader.global_basis.orthonormalized().z
		var wanted := Basis.looking_at(ahead, Vector3.UP if absf(ahead.y) < 0.95 else Vector3.BACK)
		if kept.is_empty():
			basis = wanted
		else:
			var angle := basis.get_rotation_quaternion().angle_to(wanted.get_rotation_quaternion())
			var step := FORMATION_SWING * clampi(tick - int(kept.tick), 0, 60) * NetworkTime.ticktime
			basis = basis.slerp(wanted, minf(1.0, step / angle)) if angle > 0.0001 else wanted
	var spin := Vector3.ZERO
	if not kept.is_empty() and tick > int(kept.tick) and not basis.is_equal_approx(before):
		var turned := (basis * before.inverse()).get_rotation_quaternion()
		spin = turned.get_axis() * turned.get_angle() / ((tick - int(kept.tick)) * NetworkTime.ticktime)
	leader.set_meta(&"formation", {"tick": tick, "basis": basis.orthonormalized(), "spin": spin})
	return basis


## How fast [param leader]'s formation swings round (rad/s, about this axis): its places
## move with it, up to 20 m/s, and an escort that didn't allow for it fell 200 m behind.
static func formation_spin(leader: Ship) -> Vector3:
	formation_frame(leader)
	return (leader.get_meta(&"formation") as Dictionary).get("spin", Vector3.ZERO)


## Whether it is turning to the heading to hold at its point now: by the tick, so it ends
## when the pilot leaves the helm too.
func _is_steady() -> bool:
	return absi(NetworkTime.tick - _steady_at) <= 1


## The way [param leader]'s NPC pilot holds its nose, stopping at the end of its route or
## waiting there (face), or zero.
static func _holds_facing(leader: Ship) -> Vector3:
	var slow := (leader.motion_velocity() - leader.reference_velocity()).length() <= FORMATION_SLOW
	for c in leader.get_crew():
		if not c.is_player() and c.current_console and (c.ai_pilot._is_steady() or (slow and c.ai_pilot.is_done())):
			return c.ai_pilot._nose_way(leader)
	return Vector3.ZERO


## Where to head from [param from] to get to [param to] without passing within
## [param clear] of the origin (the leader; all relative to it): [param to] itself, or a
## point out to the side the way there passes on.
static func way_past(from: Vector3, to: Vector3, clear: float) -> Vector3:
	var nearest := Geometry3D.get_closest_point_to_segment(Vector3.ZERO, from, to)
	if nearest.length() >= clear or nearest.is_equal_approx(from):
		return to  # Clear, or it only gets further from here.
	var side := nearest
	if side.length() < 1.0:  # Dead ahead: any side.
		var along := (to - from).normalized()
		side = along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT)
	return side.normalized() * clear * 1.5


## Following a beam (follow_beam): the velocity beam_wanted gives, then thrust
## and turn toward it as for a route.
func _steer_beam(ship: Ship) -> Array[Vector3]:
	var a := accelerations(ship)
	var system := System.find_for(ship)
	var limit := system.speed_limit if system and system.speed_limit > 0.0 else CRUISE_SPEED
	var to_beacon := _beam_to - ship.global_position
	var wanted := beam_wanted(to_beacon, _beam_short, limit, beam_brake(a), ship.beam.strength,
			ship.beam.toward)
	var change := wanted + ship.reference_velocity() - ship.linear_velocity
	var to_local := ship.global_basis.orthonormalized().transposed()
	return [_throttle(to_local * change, a, RESPONSE), _turn(ship, to_local, change, to_beacon)]


## The deceleration a ship with accelerations [param a] (accelerations())
## plans its braking with following a beam (owner, 2026-12-16, #22): turned
## tail-first on its main engines, FLIP_BRAKE_SHARE of them (room for the turn;
## _turn points the nose along the change wanted, so it flips when it brakes),
## or BRAKE_MARGIN of its reverse thrust if that is more. On reverse thrust
## alone a Starfury began braking from 1350 m/s 85 km out; on this, 49 km.
static func beam_brake(a: Dictionary) -> float:
	return maxf(a.reverse * BRAKE_MARGIN, a.forward * FLIP_BRAKE_SHARE)


## The velocity a ship [param to_beacon] from a beacon wants, following the
## beam to it (follow_beam): straight for it at BEAM_SPEED_SHARE of
## [param limit], no faster than it can brake from at [param brake] to stop
## [param short] before it, plus a sideways push toward the beam's middle
## ([param toward], a direction) of BEAM_GAIN * (1 - [param strength]).
## Sideways only: how fast it goes along the way is the beacon's to say.
static func beam_wanted(to_beacon: Vector3, short: float, limit: float, brake: float, strength: float,
		toward: Vector3) -> Vector3:
	var distance := to_beacon.length()
	if distance < 0.01:
		return Vector3.ZERO
	var way := to_beacon / distance
	var reach := maxf(distance - short, 0.0)
	var speed := minf(limit * BEAM_SPEED_SHARE, minf(sqrt(2.0 * brake * reach), reach * APPROACH_RATE))
	var push := toward * BEAM_GAIN * (1.0 - clampf(strength, 0.0, 1.0))
	push -= way * push.dot(way)
	return way * speed + push.limit_length(speed)


## Threading [param point]'s mouth (thread_vortex): the velocity it wants
## relative to the vortex, worked out in the vortex's frame, then thrust and
## turn toward it as for a route.
func _steer_threading(ship: Ship, point: SpaceObject) -> Array[Vector3]:
	var hazard := point.get_component(VortexHazard) as VortexHazard
	var timeline := point.get_component(VortexTimeline) as VortexTimeline
	if hazard == null:
		return [Vector3.ZERO, Vector3.ZERO]
	var tick := NetworkTime.tick
	var frame := hazard.frame_at(tick).orthonormalized()
	var vortex_velocity := OrbitRails.velocity_of(point, tick)
	var local := frame.affine_inverse() * ship.global_position
	var relative := frame.basis.inverse() * (ship.linear_velocity - vortex_velocity)
	var a := accelerations(ship)
	var brake := _planned_brake(a)
	var open := timeline != null and timeline.is_open(tick)
	var first := _going_in_first(ship)
	if open and first:
		# That one going in keeps it open for another while: enough if it is in time.
		var with := accelerations(first)
		open = _in_time(timeline, -(frame.affine_inverse() * first.global_position).z,
				-(frame.basis.inverse() * (first.motion_velocity() - vortex_velocity)).z,
				with.forward, _planned_brake(with), tick)
	elif open:
		open = _in_time(timeline, -local.z, -relative.z, a.forward, brake, tick)
	var lead := _keep_lane(ship, hazard, frame, vortex_velocity, local.z)
	var wanted := vortex_wanted(hazard, local, relative, ship.visual_radius(), brake, open,
			_lane if _lane.is_finite() else Vector2.ZERO, lead.z, Vector2(lead.x, lead.y))
	var velocity := frame.basis * wanted + vortex_velocity
	if first and not open:
		velocity += _apart(ship, first, velocity, true)  # Waiting or backing off, not in the mouth.
	var change := velocity - ship.linear_velocity
	var to_local := ship.global_basis.orthonormalized().transposed()
	# Nose down the axis once the change is small: its main engines face the way in.
	return [_throttle(to_local * change, a, RESPONSE), _turn(ship, to_local, change, -frame.basis.z)]


## The ship [param ship] goes into a vortex beside (thread_vortex), or null: none, or
## that one is through, or being taken in.
func _going_in_first(ship: Ship) -> Ship:
	var lead: Ship = _beside.get_ref() if _beside else null
	if lead == null or lead.is_queued_for_deletion() or lead.entry_ride \
			or System.find_for(lead) != System.find_for(ship):
		return null
	return lead


## The deceleration a ship with accelerations [param a] plans to stop at (m/s²).
static func _planned_brake(a: Dictionary) -> float:
	return BRAKE_MARGIN * (a.reverse if a.reverse >= a.forward * HelmCapability.FLIP_SHARE \
			else a.forward * FLIP_BRAKE_SHARE)


## Going in beside a ship (thread_vortex): moves _lane along with that ship's place in front
## of the mouth, and returns how fast (m/s) that ship slides across it (x, y), and in z the
## most speed inward that keeps this one, [param depth] in front of it, behind that ship:
## INF with nobody beside it, or once that one is through.
func _keep_lane(ship: Ship, hazard: VortexHazard, frame: Transform3D, vortex_velocity: Vector3,
		depth: float) -> Vector3:
	var lead := _going_in_first(ship)
	if lead == null:
		return Vector3(0.0, 0.0, INF)
	var there := frame.affine_inverse() * lead.global_position
	var offset := _offset_beside(ship, lead)
	if not _aside.is_finite():
		# Which side, once: the formation swings round as that ship slides onto the axis.
		var turned := frame.basis.inverse() * (formation_frame(lead) * Vector3(offset.x, 0.0, 0.0))
		_aside = Vector2(turned.x, turned.y)
		# It faces along the mouth, say: one to each side of it all the same.
		if _aside.length() < absf(offset.x) * 0.5:
			_aside = Vector2(offset.x, 0.0)
		_aside = _aside.normalized() * offset.length()
	# Well inside the safe window (an ellipse), however big they are.
	_lane = (Vector2(there.x, there.y) + _aside).limit_length(
			minf(hazard.mouth_width, hazard.mouth_height) * LANE_SHARE)
	var behind := depth - (there.z + offset.z)
	var moving := frame.basis.inverse() * (lead.motion_velocity() - vortex_velocity)
	return Vector3(moving.x, moving.y, maxf(0.0, -moving.z + behind * APPROACH_RATE))


## Whether a ship still outside the mouth of [param timeline]'s vortex, at [param depth]
## (negative: in front) and closing at [param closing], gets in before its gate closes
## it. Too close to stop, it need only make it; else with ENTRY_MARGIN to spare.
static func _in_time(timeline: VortexTimeline, depth: float, closing: float, forward: float, brake: float,
		tick: int) -> bool:
	var maker := timeline.maker()
	var control := maker.get_component(JumpGateControl) as JumpGateControl if maker else null
	if control == null or depth >= 0.0:
		return true
	var stops := closing <= 0.0 or closing * closing < 2.0 * brake * -depth
	return seconds_to_mouth(-depth, closing, forward, brake) + (ENTRY_MARGIN if stops else 0.0) \
			< control.closes_in(tick)


## About how long a ship lined up [param distance] in front of a mouth takes to go in
## (s), closing at [param closing] now, by the speeds vortex_wanted asks for. INF when
## over a minute.
static func seconds_to_mouth(distance: float, closing: float, forward: float, brake: float) -> float:
	const STEP := 0.5
	var t := 0.0
	var speed := closing
	while distance > 0.0:
		speed = minf(speed + forward * STEP, _entry_speed(distance, brake))
		distance -= speed * STEP
		t += STEP
		if t > 60.0:
			return INF
	return t


## In at ENTRY_SPEED from STAGE; further out (a hyperspace exit opens as a
## ship comes within 15 km of its beacon) as fast as it can still slow to
## that by STAGE, rather than crawl the whole way (above CRUISE_SPEED there:
## the zone's speed limit still holds).
static func _entry_speed(distance: float, brake: float) -> float:
	return sqrt(ENTRY_SPEED * ENTRY_SPEED + 2.0 * brake * maxf(distance - STAGE, 0.0))


## The velocity a ship of [param radius] at [param local] moving at
## [param relative] (the vortex's frame, relative to it) wants, threading the
## mouth of [param hazard]'s vortex, planning to stop at [param brake] m/s².
## In only when [param open] (fully open) and lined up, and only while
## VortexApproach.predict sees no wall and a crossing inside the safe window.
## [param lane]: where on the mouth it goes in, off the axis, itself sliding across it at
## [param slide]. [param most]: no faster in.
static func vortex_wanted(hazard: VortexHazard, local: Vector3, relative: Vector3, radius: float,
		brake: float, open: bool, lane := Vector2.ZERO, most := INF,
		slide := Vector2.ZERO) -> Vector3:
	if hazard.is_inside(local):
		# Open, its entry ride takes it at once; not open, braking can't take it
		# back out through the mouth in time: either way, no thrust.
		return relative
	var across := Vector2(local.x, local.y)
	var off := across.length()
	var side := across / off if off > 1.0 else Vector2.RIGHT
	var to_lane := across - lane
	var off_lane := to_lane.length()
	var speed := relative.length()
	var look := VortexApproach.predict(hazard, local, relative, radius,
			VORTEX_LOOKAHEAD + speed / maxf(brake, 0.1))
	if local.z < 0.0 or (local.z < radius + VortexApproach.MARGIN and off_lane >= LINED_UP):
		# Behind the mouth, or level with it off the axis: out beyond the rim,
		# then forward to STAGE, never across the cone. (On the axis this close
		# it is going in: on.)
		var clear := maxf(hazard.mouth_width, hazard.mouth_height) + radius + ROUND_CLEARANCE
		if off < clear - 50.0:
			return Vector3(side.x, side.y, 0.0) * _closing_speed(clear - off, brake)
		return Vector3(0.0, 0.0, _closing_speed(STAGE - local.z, brake))
	# In front: onto the axis (or its lane), then in.
	# Near the axis gently, under LINED_UP_DRIFT, so closing on it doesn't
	# itself count as drifting off it.
	var side_of_lane := to_lane / off_lane if off_lane > 1.0 else Vector2.RIGHT
	var lateral := -side_of_lane * (_closing_speed(off_lane, brake) if off_lane > LINED_UP \
			else off_lane / LINED_UP * LINED_UP_DRIFT * 0.5) + slide
	var drift := (Vector2(relative.x, relative.y) - slide).length()  # Off its lane, as that moves.
	var lined_up := off_lane < LINED_UP and drift < LINED_UP_DRIFT
	# Already on its way in: a little more slack, so it doesn't stop and start.
	if relative.z < -ENTRY_SPEED * 0.5:
		lined_up = off_lane < LINED_UP * 1.5 and drift < LINED_UP_DRIFT * 2.0
	var bad_way: bool = look.wall < INF or (look.crosses < INF and not look.safe)
	if open and lined_up and not bad_way:
		return Vector3(lateral.x, lateral.y, -minf(_entry_speed(local.z, brake), most))
	# Not going in (yet): no nearer the mouth than STAGE, stopping there in time.
	var inward := -_closing_speed(local.z - STAGE, brake)
	return Vector3(lateral.x, lateral.y, inward)


## Speed toward a point [param distance] away (negative: away from it) that it
## can still stop from at [param brake], easing in near it; at most cruise.
static func _closing_speed(distance: float, brake: float) -> float:
	var d := absf(distance)
	return signf(distance) * minf(CRUISE_SPEED, minf(sqrt(2.0 * brake * d), d * APPROACH_RATE))


## Engaging [param enemy]: match its velocity, close to (or open out to)
## STANDOFF, point the nose at the lead point and fire when on it.
func _steer_engaging(ship: Ship, enemy: Ship) -> Array[Vector3]:
	var a := accelerations(ship)
	var to_enemy := enemy.global_position - ship.global_position
	var distance := to_enemy.length()
	var reach := reach_of(enemy)
	var gap := distance - STANDOFF - reach
	var closing := clampf(gap * CLOSING_RATE, -CRUISE_SPEED, CRUISE_SPEED)
	# No faster in than it can still brake from to the target's speed by STANDOFF.
	if gap > 0.0:
		closing = minf(closing, sqrt(2.0 * a.reverse * BRAKE_MARGIN * gap))
	var wanted := enemy.linear_velocity + (to_enemy / maxf(distance, 0.01)) * closing
	var change := wanted - ship.linear_velocity
	var to_local := ship.global_basis.orthonormalized().transposed()
	var guns := gun_axis(ship)
	var lead := lead_point(ship.global_position, ship.linear_velocity, enemy.global_position,
			enemy.linear_velocity, guns.speed) - ship.global_position
	# The guns on the lead point, not the velocity change: _turn points the nose,
	# so it is given the lead turned by however far the guns sit off the nose.
	var nose := -ship.global_basis.z.normalized()
	var aim := lead
	var off := guns.axis.angle_to(nose) as float
	if off > 0.001 and off < PI - 0.001:
		aim = Quaternion(guns.axis, nose) * lead
	# The line of sight to the lead point turns at r x v / r² (v: the target's
	# velocity relative to ours).
	var los_spin := Vector3.ZERO
	if lead.length_squared() > 1.0:
		los_spin = lead.cross(enemy.linear_velocity - ship.linear_velocity) / lead.length_squared()
	var rotation := _turn(ship, to_local, aim, aim, los_spin)
	# The integral: how far off the nose has been, and for how long, on pitch and yaw.
	var want := (to_local * aim).normalized() if aim.length() > 0.01 else Vector3.FORWARD
	var aim_error := Vector3.FORWARD.cross(want)
	if aim_error.length() > 0.000001:
		aim_error = aim_error.normalized() * Vector3.FORWARD.angle_to(want)
	_aim_integral = (_aim_integral + Vector3(aim_error.x, aim_error.y, 0.0) / 60.0).clamp(
			-Vector3.ONE * AIM_INTEGRAL_MAX, Vector3.ONE * AIM_INTEGRAL_MAX) \
			if aim_error.length() < AIM_INTEGRAL_WITHIN else Vector3.ZERO
	rotation = (rotation + _aim_integral * (turn_gains(ship).integral as Vector3)).clamp(-Vector3.ONE, Vector3.ONE)
	if guns.speed > 0.0 and distance <= FIRE_RANGE + reach and lead.length() > 0.01:
		var miss: float = lead.length() * sin(guns.axis.angle_to(lead))
		_fire = guns.axis.dot(lead) > 0.0 and miss <= FIRE_MISS \
				and line_clear(ship, enemy, guns.axis, distance)
	return [_throttle(to_local * change, a, RESPONSE), rotation]


## How far [param enemy]'s hull reaches from its origin, for standing off and
## firing: a station's or capital's (Babylon 5 is kilometres long; PvE Raiders
## attack it, owner 2026-12-07), so a fighter keeps STANDOFF from its hull, not
## its middle; 0 for small craft, whose standoff is from their origin.
static func reach_of(enemy: Ship) -> float:
	return enemy.visual_radius() if enemy.is_station or enemy.is_capital else 0.0


## Whether the first hull along [param axis] from [param ship], out to
## [param distance], is [param enemy]'s or none: bolts hit anything, friend or
## not, so it holds fire rather than shoot through one. Tested as shots are,
## each hull near the line in its own frame (ShotField.first_hull_along): a ray
## in the system's space missed hulls far from the origin, so NPCs fired
## through friends beside Babylon 5 in Ran (a bounding sphere was too coarse:
## Babylon 5's covers kilometres round a fighter just launched from it).
static func line_clear(ship: Ship, enemy: Ship, axis: Vector3, distance: float,
		from := Vector3.INF) -> bool:
	var system := System.find_for(ship)
	if system == null:
		return true
	# From [param from] when given (a turret's guns), else the ship's centre.
	var start := from if from.is_finite() else ship.global_position
	var end := start + axis * distance
	var near := system.shots.ships_near_line(start, end, ship)
	if near.all(func(pair: Array) -> bool: return pair[0] == enemy):
		return true  # Only the enemy near the line: hit or not, nothing else is.
	var struck := system.shots.first_hull_along(start, end, near)
	return struck == null or struck == enemy


## Where to aim from [param from] (moving at [param from_velocity]) to hit a
## target at [param at] moving at [param velocity] with bolts of [param speed]
## m/s that carry the shooter's velocity: the target's position when a bolt
## meets it. Where no bolt can catch it, its position now.
static func lead_point(from: Vector3, from_velocity: Vector3, at: Vector3, velocity: Vector3,
		speed: float) -> Vector3:
	if speed <= 0.0:
		return at
	var r := at - from
	var v := velocity - from_velocity  # The bolt carries the shooter's velocity.
	# |r + v t| = speed t: (v.v - s²) t² + 2 (r.v) t + r.r = 0, smallest t > 0.
	var qa := v.dot(v) - speed * speed
	var qb := 2.0 * r.dot(v)
	var qc := r.dot(r)
	var t := -1.0
	if absf(qa) < 0.000001:
		t = -qc / qb if absf(qb) > 0.000001 else -1.0
	else:
		var disc := qb * qb - 4.0 * qa * qc
		if disc >= 0.0:
			var root := sqrt(disc)
			var t1 := (-qb - root) / (2.0 * qa)
			var t2 := (-qb + root) / (2.0 * qa)
			t = minf(t1, t2) if minf(t1, t2) > 0.0 else maxf(t1, t2)
	if t <= 0.0:
		return at
	return from + r + v * t


## {"axis": the direction [param ship]'s guns fire (unit, system space; +z of
## its Gun nodes), "speed": their bolt speed} from its Guns node, or speed 0
## when it has none.
static func gun_axis(ship: Ship) -> Dictionary:
	var guns := ship.get_node_or_null("Guns")
	var axis := Vector3.ZERO
	var speed := 0.0
	var count := 0
	if guns:
		for g in guns.get_children():
			if g is Gun:
				axis += g.global_basis.z.normalized()
				speed += g.speed
				count += 1
	if count == 0:
		return {"axis": -ship.global_basis.z.normalized(), "speed": 0.0}
	return {"axis": axis.normalized(), "speed": speed / count}


## Per-axis throttle toward the velocity change [param change_local].
static func _throttle(change_local: Vector3, a: Dictionary, response := RESPONSE) -> Vector3:
	var t := Vector3.ZERO
	t.x = clampf(change_local.x / (a.lateral * response), -1.0, 1.0) if a.lateral > 0.0 else 0.0
	t.y = clampf(change_local.y / (a.vertical * response), -1.0, 1.0) if a.vertical > 0.0 else 0.0
	# -Z is forward: the main engines push toward -Z, the reverse ones toward +Z.
	var along: float = a.forward if change_local.z < 0.0 else a.reverse
	t.z = clampf(change_local.z / (along * response), -1.0, 1.0) if along > 0.0 else 0.0
	return t


## Rotation throttle turning the nose (-Z) toward the velocity change wanted,
## or toward the target once that change is small; roll is only damped.
## [param aim_spin]: how fast the aim itself turns (system space, rad/s), as a
## crossing target's line of sight does. Spin is damped toward it, not to zero,
## so the nose keeps up instead of trailing by spin x damping / gain (2.5
## degrees, 40 m at 1 km, for a Starfury crossing at 100 m/s).
static func _turn(ship: Ship, to_local: Basis, change: Vector3, to_target: Vector3,
		aim_spin := Vector3.ZERO) -> Vector3:
	var aim := change if change.length() > SETTLE_SPEED else to_target
	var spin := ship.local_angular_velocity
	var want_spin := to_local * aim_spin
	want_spin.z = 0.0  # No roll wanted.
	var rotation := (want_spin - spin) * (turn_gains(ship).damping as Vector3)
	if aim.length() > 0.01:
		var nose := Vector3(0, 0, -1)
		var want := (to_local * aim).normalized()
		var axis := nose.cross(want)
		var angle := nose.angle_to(want)
		if axis.length() < 0.0001 and angle > 1.0:
			axis = Vector3.UP  # Straight behind: turn either way.
		if axis.length() > 0.0001:
			var turn := axis.normalized() * angle * TURN_GAIN
			rotation.x += turn.x
			rotation.y += turn.y
	return rotation.clamp(-Vector3.ONE, Vector3.ONE)


## How hard [param ship]'s pilot damps its spin and corrects a standing aim
## error, per axis (pitch, yaw, roll): {"damping", "integral"}. A turn is a
## spring (TURN_GAIN x angle) and a damper, pushed at the ship's own turning
## acceleration a: its damping ratio is damping / 2 x sqrt(a / TURN_GAIN). With
## the Starfury's gains a Raider fighter (0.26 rad/s²) had 0.18: it swung 10 to
## 30 degrees across its target for good, and the integral fed the swing (it
## does once above a x damping x TURN_GAIN; a quarter of that is safe).
## Measured once per ship, as accelerations, but not while it is held still (a
## VortexRide): a frozen body's inertia reads as 1, which looked like a ship that
## turns in an instant.
static func turn_gains(ship: Ship) -> Dictionary:
	if ship.has_meta(&"ai_turn_gains"):
		return ship.get_meta(&"ai_turn_gains")
	var damping := Vector3.ONE * SPIN_DAMPING
	var integral := Vector3.ONE * AIM_INTEGRAL_GAIN
	var engines := ship.get_node_or_null("Engines")
	var body := PhysicsServer3D.body_get_direct_state(ship.get_rid())
	if engines and body and not ship.freeze:
		# In the ship's frame, as FlightIntegrator takes it.
		var r := body.transform.basis.orthonormalized()
		var inverse_inertia := r.transposed() * body.inverse_inertia_tensor * r
		var measured := false
		for i in 3:
			var a := INF  # The weaker way round, of those it can turn.
			for way: float in [1.0, -1.0]:
				var axis := Vector3.ZERO
				axis[i] = way
				engines.request_thrust(Vector3.ZERO, axis)
				var turn: float = engines.torque_force[i] * way * inverse_inertia[i][i]
				if turn > 0.0:
					a = minf(a, turn)
			if a < INF:
				measured = true
				damping[i] = maxf(SPIN_DAMPING, 2.0 * TURN_DAMPING_RATIO * sqrt(TURN_GAIN / a))
				integral[i] = minf(AIM_INTEGRAL_GAIN, 0.25 * a * damping[i] * TURN_GAIN)
		engines.request_thrust(Vector3.ZERO, Vector3.ZERO)
		if measured:  # Else its jets aren't ready, or are all out: ask again.
			ship.set_meta(&"ai_turn_gains", {"damping": damping, "integral": integral})
	return {"damping": damping, "integral": integral}


## The ship's accelerations at full throttle, m/s²: "forward" (main engines),
## "reverse", "lateral" and "vertical" (the weaker of each pair). Measured the
## way its engines really push (Engines.request_thrust, then their net force):
## many thrusters are angled, so their rated forces don't simply add up.
## Measured once per ship; the helm sets the real throttles later the same
## tick, so measuring leaves nothing behind.
static func accelerations(ship: Ship) -> Dictionary:
	if ship.has_meta(&"ai_accelerations"):
		return ship.get_meta(&"ai_accelerations")
	var out := {"forward": 0.0, "reverse": 0.0, "lateral": 0.0, "vertical": 0.0}
	var engines := ship.get_node_or_null("Engines")
	if engines == null or ship.mass <= 0.0:
		return out
	out.forward = _push(engines, Vector3(0, 0, -1), ship.mass)
	out.reverse = _push(engines, Vector3(0, 0, 1), ship.mass)
	out.lateral = minf(_push(engines, Vector3(1, 0, 0), ship.mass), _push(engines, Vector3(-1, 0, 0), ship.mass))
	out.vertical = minf(_push(engines, Vector3(0, 1, 0), ship.mass), _push(engines, Vector3(0, -1, 0), ship.mass))
	engines.request_thrust(Vector3.ZERO, Vector3.ZERO)
	ship.set_meta(&"ai_accelerations", out)
	return out


## Acceleration along [param direction] (ship frame) at full throttle that way.
static func _push(engines: Node, direction: Vector3, mass: float) -> float:
	engines.request_thrust(direction, Vector3.ZERO)
	return maxf(engines.linear_force.dot(direction), 0.0) / mass


## The middles of [param area]'s shapes (its boxes), in system space.
static func boxes_of(area: Area3D) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for shape in area.get_children():
		if shape is CollisionShape3D:
			out.append((shape as CollisionShape3D).global_position)
	return out
