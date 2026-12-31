class_name HyperspaceNav
extends RefCounted
## Server: how every NPC finds its way in hyperspace (owner, 2026-12-31, #109), whatever it is there
## for. Off the beams a ship alone is lost (LostInHyperspace), so it goes from beacon to beacon
## along them, by the shortest way (BeamRoutes, as players' courses do).
##
## No job asks for a route: it tells its pilot where to go (AiPilot.follow_beam) and BeamFlight
## flies the way worked out here. Nothing about it is remembered elsewhere, so a pilot that starts
## anew, after a fight or a jump, works it out again from where it is.

## How far from a beacon it only passes it goes by, m: clear of the vortices that open there.
const PASS_ASIDE := 4000.0
## A turn from one beam to the next begins and ends within this of the beacon, m: well inside
## its halo (30 km), where the ship is never without a signal.
const TURN_ROOM := 20000.0
## How far a vortex at a beacon may reach along its axis, m, with room (pass_point).
const VORTEX_REACH := 15000.0
## How near a beam's middle a place counts as on it, m.
const ON_IT := 1.0
## Ways round a beacon that pass_point chooses from.
const SIDES := 16


## The places to fly to in turn from [param from] to [param to] in [param hyperspace]: the
## beacons to pass, then [param to] itself, a beacon or any place on a beam. Only [param to] when
## a beam received here leads to it, or none does at all. From off every beam, by the nearest.
static func way(hyperspace: System, from: Vector3, to: Vector3) -> PackedVector3Array:
	var straight := PackedVector3Array([to])
	var beams := _beams(hyperspace)
	var goals := beams.filter(func(b: Array) -> bool: return to.distance_to(_on(b, to)) < ON_IT)
	if goals.is_empty():
		return straight
	var starts := beams.filter(func(b: Array) -> bool:
			return from.distance_to(_on(b, from)) <= TachyonBeams.reach_beside(b, from))
	if starts.is_empty():
		beams.sort_custom(func(a: Array, b: Array) -> bool:
				return from.distance_squared_to(_on(a, from)) < from.distance_squared_to(_on(b, from)))
		starts = beams.slice(0, 1)
	for beam: Array in starts:
		if beam in goals:
			return straight
	var places := {}
	var pairs := PackedInt64Array()
	for beam: Array in beams:
		for beacon: SpaceObject in beam:
			places[beacon.ship_id] = beacon.global_position
			pairs.append(beacon.ship_id)
	var goal_ends := _ends(goals, to)
	var best := straight
	var least := INF
	for a: SpaceObject in _ends(starts, from):
		# Along the beam it is on; the nearest of them, when several lead to that beacon.
		var on := INF
		for beam: Array in starts:
			if a in beam:
				on = minf(on, from.distance_to(_on(beam, from)) + _on(beam, from).distance_to(a.global_position))
		for b: SpaceObject in goal_ends:
			var route := BeamRoutes.find(places, pairs, a.ship_id, b.ship_id)
			if route.is_empty():
				continue
			var far := on + BeamRoutes.length_of(places, route) + b.global_position.distance_to(to)
			if far < least:
				least = far
				best = PackedVector3Array()
				for id in route:
					if from.distance_to(places[id]) >= ON_IT:
						best.append(places[id])
				if best.is_empty() or best[-1].distance_to(to) >= ON_IT:
					best.append(to)
	return best


## The beacons at the ends of [param beams], each once; only the one at [param place], if there is one.
static func _ends(beams: Array[Array], place: Vector3) -> Array[SpaceObject]:
	var out: Array[SpaceObject] = []
	for beam in beams:
		for beacon: SpaceObject in beam:
			if beacon.global_position.distance_to(place) < ON_IT:
				return [beacon]
			if beacon not in out:
				out.append(beacon)
	return out


## How long [param points] are, flown in turn from [param from], m (way).
static func length_of(from: Vector3, points: PackedVector3Array) -> float:
	var out := 0.0
	for point in points:
		out += from.distance_to(point)
		from = point
	return out


## Whether beams lead from the beacon at [param from] to the one at [param to].
static func joined(hyperspace: System, from: Vector3, to: Vector3) -> bool:
	var ends := _beams(hyperspace)
	var reached: Array[Vector3] = [from]
	var i := 0
	while i < reached.size():
		if reached[i].distance_to(to) < ON_IT:
			return true
		for beam: Array in ends:
			for side in 2:
				var here: Vector3 = beam[side].global_position
				var there: Vector3 = beam[1 - side].global_position
				if here.distance_to(reached[i]) < ON_IT and there not in reached:
					reached.append(there)
		i += 1
	return false


## How fast a ship that can change its velocity by [param push] m/s² may come to a turn of
## [param angle] and still make it within TURN_ROOM. The turn takes |change| / push, half of it
## before the corner; INF straight on.
static func corner_speed(angle: float, push: float) -> float:
	var bend := sin(angle / 2.0)
	return sqrt(push * TURN_ROOM / bend) if bend > 1e-4 else INF


## How far before the corner a ship at [param speed] begins that turn, m (corner_speed).
static func turn_distance(speed: float, angle: float, push: float) -> float:
	return speed * speed * sin(angle / 2.0) / maxf(push, 0.01)


## Where a ship from [param from] to [param to] goes past [param beacon]: PASS_ASIDE from it, on the
## side farthest from the vortices that may stand there. Those lie along [param ahead]
## (System.hyperspace_ahead, ships coming out) and across it, where ships wait to go in
## (NpcTravel.exit_hold).
static func pass_point(beacon: Vector3, ahead: Vector3, from: Vector3, to: Vector3) -> Vector3:
	var along := from.direction_to(beacon) + beacon.direction_to(to)
	if along.length() < 0.1:  # Right back the way it came.
		along = from.direction_to(beacon)
	along = along.normalized()
	var side := along.cross(Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT).normalized()
	var axes: Array[Vector3] = []
	if ahead != Vector3.ZERO:
		axes = [ahead.normalized(), JumpDrive.upright_mouth(-ahead).x]
	var best := beacon + side * PASS_ASIDE
	var widest := -1.0
	for i in SIDES:
		var at := beacon + side.rotated(along, TAU * i / SIDES) * PASS_ASIDE
		var clear := INF
		for leg: Vector3 in [from, to]:
			clear = minf(clear, beacon.distance_to(Geometry3D.get_closest_point_to_segment(beacon, at, leg)))
			for axis in axes:
				var near := Geometry3D.get_closest_points_between_segments(at, leg,
						beacon - axis * VORTEX_REACH, beacon + axis * VORTEX_REACH)
				clear = minf(clear, near[0].distance_to(near[1]))
		if clear > widest + 1.0:
			widest = clear
			best = at
	return best


## The way ships come out at the beacon at [param place] (System.hyperspace_ahead), or zero.
static func ahead_at(hyperspace: System, place: Vector3) -> Vector3:
	for route: BeaconRoute in hyperspace.get_tree().get_nodes_in_group(BeaconRoute.GROUP):
		if route.object and route.object.get_viewport() == hyperspace and is_instance_valid(route.system) \
				and route.object.global_position.distance_to(place) < ON_IT:
			return route.system.hyperspace_ahead
	return Vector3.ZERO


## Whether [param ship] only passes [param beacon], so that its gate stays shut (BeaconRoute, which opens
## it for ships within [param within]): its NPC pilot follows the beams to a place further off than that, a player
## has a course to another (NavCharts), or it keeps beside a ship that does.
static func passes_by(ship: Ship, beacon: SpaceObject, within: float, beside := true) -> bool:
	var galaxy := Galaxy.find_for(ship)
	if galaxy and galaxy.charts.passes_by(ship, beacon.ship_id):
		return true
	for c in ship.get_crew():
		if (c.is_player() and not c.ai_flies) or c.current_console == null or c.current_console.get_capability(HelmCapability) == null:
			continue
		if c.ai_pilot.following_beam():
			return c.ai_pilot.beam_goal().distance_to(beacon.global_position) > within
		var leader := c.ai_pilot.escorting()
		return beside and leader != null and passes_by(leader, beacon, within, false)
	return false


static func _beams(hyperspace: System) -> Array[Array]:
	return hyperspace.beams.list().filter(func(b: Array) -> bool:
			return is_instance_valid(b[0]) and is_instance_valid(b[1]))


static func _on(beam: Array, at: Vector3) -> Vector3:
	return Geometry3D.get_closest_point_to_segment(at, beam[0].global_position, beam[1].global_position)
