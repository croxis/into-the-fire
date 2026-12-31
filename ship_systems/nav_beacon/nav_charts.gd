class_name NavCharts
extends Node
## The hyperspace network as each side knows it, and the course a player set on it (#109;
## owner, 2026-12-31). A child of Galaxy on server and clients alike (RPCs need the same path).
##
## The server makes a chart from the world as it is now (chart_for): who claims a system, whether
## its gate stands and which beams there are can all change. Each player's client is sent its
## top-level faction's, again whenever it changes, and nothing else. A star not explored
## (uncharted) is on it only where a beam from a charted one ends, without name, owner or gate:
## what is left out here a modified client can't show. Exploration is not built: all is charted.
##
## A course is a beacon to go to. It is guidance only: the client works out the way (route_from)
## and the next beacon to fly to (waypoint), afresh each time, so a ship that strays is
## given another way. The server keeps it only so that beacons passed on the way leave their
## gates shut (BeaconRoute), and ends it when the player gets there.

## Another chart, or another course.
signal changed()

const INTERVAL := 0.5
const M_PER_LY := 30000.0

## This machine's player's chart. stars: beacon ID -> {place, charted} and, charted, {title,
## owner (faction ID, 0 neutral), gate (it stands)}; beams: pairs of beacon IDs; here: the beacon
## of the system the player is in, 0 in hyperspace; m_per_ly: the scale; speed: the limit there, m/s.
var chart := empty()
## The beacon this machine's player wants to get to; 0: none.
var course := 0

## Server: metres of hyperspace a light year (Scenario.hyperspace_m_per_ly).
var m_per_ly := M_PER_LY
## Server: top-level faction ID -> {system name: true}, the systems it has not explored.
var unexplored := {}

var _galaxy: Galaxy
var _since := 0.0
var _sent := {}  # Server: peer -> the chart it was last sent.
var _courses := {}  # Server: peer -> beacon ID.


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy
	name = "NavCharts"


func _ready() -> void:
	multiplayer.peer_disconnected.connect(func(peer: int) -> void:
			_sent.erase(peer)
			_courses.erase(peer))


## A chart with nothing on it.
static func empty() -> Dictionary:
	return {"stars": {}, "beams": PackedInt64Array(), "here": 0, "m_per_ly": M_PER_LY, "speed": 0.0}


## The world is gone, or this machine left it.
func forget_world() -> void:
	_sent.clear()
	_courses.clear()
	unexplored.clear()
	chart = empty()
	course = 0
	changed.emit()


func _process(delta: float) -> void:
	_since += delta
	if _since < INTERVAL:
		return
	_since = 0.0
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and _galaxy.has_world():
		update()


# The server's side --------------------------------------------------------------

## Server: sends every player whose chart changed the new one, and ends courses that are done.
func update() -> void:
	var here := multiplayer.get_unique_id()
	for peer: int in [here] + Array(multiplayer.get_peers()):
		var character := _character_of(peer)
		if character == null:
			continue
		var now := chart_for(character)
		if _sent.get(peer) != now:
			_sent[peer] = now
			if peer == here:
				receive(now)
			else:
				_receive_chart.rpc_id(peer, now)
		var to: int = _courses.get(peer, 0)
		if to != 0 and (to == now.here or not now.stars.has(to)):
			_courses.erase(peer)
			if peer == here:
				end_course(to)
			else:
				_end_course.rpc_id(peer, to)


## Server: what [param character]'s side knows of the network, as chart has it.
func chart_for(character: Character) -> Dictionary:
	var out := empty()
	var hyperspace := _galaxy.zones.hyperspace()
	if hyperspace == null:
		return out
	out.m_per_ly = m_per_ly
	out.speed = hyperspace.speed_limit
	var top := character.faction.top_faction if character.faction else null
	var unknown: Dictionary = unexplored.get(top.faction_id, {}) if top else {}
	var zone := character.current_ship.get_current_system() if character.current_ship else null
	for object in hyperspace.get_objects():
		var route := object.get_component(BeaconRoute) as BeaconRoute
		if route == null or not is_instance_valid(route.system) or object.is_queued_for_deletion():
			continue
		if route.system == zone:
			out.here = object.ship_id
		if unknown.has(String(route.system.name)):
			continue
		out.stars[object.ship_id] = {"place": object.global_position, "charted": true, "title": route.system.title(),
				"owner": _owner_of(route.system), "gate": route.gate() != null}
	var charted: Dictionary = out.stars.duplicate()
	for beam in hyperspace.beams.list():
		if not is_instance_valid(beam[0]) or not is_instance_valid(beam[1]) \
				or not (charted.has(beam[0].ship_id) or charted.has(beam[1].ship_id)):
			continue
		out.beams.append_array([beam[0].ship_id, beam[1].ship_id])
		for end: SpaceObject in beam:
			if not out.stars.has(end.ship_id):
				out.stars[end.ship_id] = {"place": end.global_position, "charted": false}
	return out


## The top-level faction that claims [param system], 0 for none.
func _owner_of(system: System) -> int:
	var claimant := _galaxy.factions.get_by_id(system.claimed_by_id) if system.claimed_by_id else null
	return claimant.top_faction.faction_id if claimant else 0


@rpc("any_peer", "call_remote", "reliable")
func _request_course(to: int) -> void:
	if multiplayer.is_server():
		course_for_peer(multiplayer.get_remote_sender_id(), to)


## Server: the player on [param peer] wants to go to beacon [param to], 0 for nowhere. One that is
## not on the chart they were sent counts as nowhere.
func course_for_peer(peer: int, to: int) -> void:
	if to != 0 and _sent.get(peer, empty()).stars.has(to):
		_courses[peer] = to
	else:
		_courses.erase(peer)


## Server: whether the player who flies [param ship] is on the way to another beacon than
## [param beacon_id], so its gate stays shut for them (owner, 2026-12-28, #109). Nobody's
## course, an NPC's ship included: false, it opens for any ship as before.
func passes_by(ship: Ship, beacon_id: int) -> bool:
	if _courses.is_empty():
		return false
	var pilot := ship.remote_pilot()
	if pilot == null:
		pilot = ship.local_pilot()
	var to: int = _courses.get(pilot.multiplayer_id, 0) if pilot else 0
	return to != 0 and to != beacon_id


func _character_of(peer: int) -> Character:
	var player: Player = _galaxy.get_node("Players").find_player_by_netid(peer)
	return _galaxy.zones.player_character(player.player_id) if player else null


# The player's side ---------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func _receive_chart(now: Dictionary) -> void:
	receive(now)


@rpc("authority", "call_remote", "reliable")
func _end_course(to: int) -> void:
	end_course(to)


func receive(now: Dictionary) -> void:
	chart = now
	changed.emit()


## The course to [param to] is over. Not one set since.
func end_course(to: int) -> void:
	if course == to:
		course = 0
		changed.emit()


## Sets a course to beacon [param to], or 0 for none. Not to where the player is already.
func set_course(to: int) -> void:
	course = to if chart.stars.has(to) and to != chart.here else 0
	if multiplayer.is_server():
		course_for_peer(multiplayer.get_unique_id(), course)
	else:
		_request_course.rpc_id(1, course)
	changed.emit()


## Every star's place on the chart, by beacon ID (BeamRoutes).
func places() -> Dictionary:
	var out := {}
	for id: int in chart.stars:
		out[id] = chart.stars[id].place
	return out


## What to call star [param id].
func title_of(id: int) -> String:
	var star: Dictionary = chart.stars.get(id, {})
	return star.title if star.get("charted", false) else "Uncharted"


## The beacon [param ship], in hyperspace, should fly to next for beacon [param to], and the way
## from there: {id, place, route: beacon IDs from it to [param to]}. Only beacons the ship has the
## signal of count, those in its halo or at the ends of its beam, so {} as soon as it has lost it
## (owner, 2026-12-31). {} too when no beam leads there.
func waypoint(ship: Ship, to: int) -> Dictionary:
	if ship == null or to == 0 or (ship.beam.strength <= 0.0 and ship.beam.relays.is_empty()):
		return {}
	var at := ship.global_position
	var all := places()
	var near := ship.beam.relays if not ship.beam.relays.is_empty() else BeamRoutes.nearest_beam(all, chart.beams, at)
	var best := {}
	var least := INF
	for id in near:
		var route := BeamRoutes.find(all, chart.beams, id, to)
		if route.is_empty():
			continue
		var way := at.distance_to(all[id]) + BeamRoutes.length_of(all, route)
		if way < least:
			least = way
			best = {"id": id, "place": all[id], "route": route}
	return best


## The way to beacon [param to] from where [param ship] is: from its system's beacon, or in
## hyperspace from its next (waypoint). Empty: none, or the ship has no signal.
func route_from(ship: Ship, to: int) -> PackedInt64Array:
	if chart.here != 0:
		return BeamRoutes.find(places(), chart.beams, chart.here, to)
	return waypoint(ship, to).get("route", PackedInt64Array())
