extends SubViewport
class_name System
## A star system: one zone. The SubViewport gives it its own World3D (rendering,
## physics space, audio); ships, bolts and spawners sit directly under it. It is
## never shown itself: ZoneView draws the viewed zone in the main window.

## An arena: the wings of a carrier's air group fight each other
## (Hostility.hostile_to). Set by a scenario
## (Scenario.arena_systems: Ran in PvP).
@export var arena := false
## Play-testing: players may take any console aboard the ship they're on,
## whatever its rank or side (Console.refusal); they still never displace
## another player (owner, 2026-11-29). Set by a scenario
## (Scenario.any_console_systems: Ran in the Sandbox and PvP).
@export var players_use_any_console := false
## The faction that claims this system (Scenario.claimed_systems), 0 for neutral space. Clients
## are told (WorldReplicator): where a side attacks depends on it (Hostility).
## Commanders keep different patrols at home and elsewhere (CommanderPatrol).
var claimed_by_id := FactionRegistry.NO_FACTION
## What this zone's space does to sensors (fog of war; SensorMedium). None is
## clear space; hyperspace dulls them.
@export var sensor_medium: SensorMedium
## Content ID of this system's bodies on Kepler rails (a CelestialSystem, e.g.
## b5:epsilon_eridani); empty for none (hyperspace, the test arena).
@export var celestial_system_id: StringName

## Whether a contact lost here leaves a ghost on the HUD (FogOfWar, N5c).
## Hyperspace leaves none (owner, 2026-12-12): what drops out of detection
## there just goes.
@export var leaves_ghosts := true
## How far a side's ships share what they are and see here, in metres (FogOfWar.view_of);
## 0: anywhere in the zone. 30 km in hyperspace (owner, 2026-12-27), a beacon's halo: a
## pilot found their way by friends' markers, and never got lost.
@export var share_range_m := 0.0
## Whether flight assist can brake a ship here (HelmCapability autobreak). Not
## in hyperspace (owner, 2026-12-13): a ship there coasts on until its pilot
## pushes the other way. But in a nav beacon's halo it can (owner, 2026-12-28):
## ask autobreak_works_at.
@export var autobreak_works := true
## Whether HUDs show how the ship moves. Not in hyperspace (owner, 2026-12-13):
## no velocity bars and no speed, but in a nav beacon's halo: ask velocity_shown_at.
@export var velocity_shown := true
## The fastest a ship flies here, m/s; 0: no limit but the engine's own.
## Hyperspace: 1.5 km/s (owner, 2026-12-14; was 2), until fuel or heat limits ships.
@export var speed_limit := 0.0
## How fast the medium itself usually moves here, m/s (HyperspaceCurrents); 0:
## it doesn't. Hyperspace: 60.
@export var currents_rms := 0.0
## How long a ship here that detects no nav beacon and no other ship lasts, seconds, before
## it is destroyed (LostInHyperspace); 0: nobody gets lost. Hyperspace: 60 (owner, 2026-12-28).
@export var lost_after_seconds := 0.0
## Its name for players, over its star's name in the catalogue ("Epsilon Eridani"
## for Ran; a nav beacon is "Epsilon Eridani Beacon"). Empty: title() goes without.
@export var display_name := ""

## hyperspace_point when it has none.
const NO_HYPERSPACE_POINT := Vector3.INF

## Its star's proper name in the star catalogue ("Ran", "Sol"): its place in
## hyperspace (StarPlaces). Empty: none.
@export var star_name := ""

## Server: where this system's jump gate leads in hyperspace, in hyperspace's
## coordinates, or NO_HYPERSPACE_POINT (its gates' ships then come out at their
## own coordinates). Its star's place, or a scenario's own choice
## (WorldBuilder.hyperspace_point_of).
var hyperspace_point := NO_HYPERSPACE_POINT
## Server: the way to the nearest other beacon from there, which ships coming
## in face (JumpDrive.hyperspace_frame); zero with none (NavBeacons.place_all).
var hyperspace_ahead := Vector3.ZERO

## Where this system's bodies are, by time (addons/kepler), in this zone's
## frame: the star at the origin, 1 unit = 1 m. Built on every peer from the
## content, nothing synced. Null without [member celestial_system_id].
var ephemeris: Ephemeris

var ship_scan_timer := Timer.new()
## Server: once a second, NPC crew take the consoles aboard their ships
## (CrewConsoles.fill).
var crew_timer := Timer.new()
## Ticks one step here covers: 1, or more while no player is here (ZoneStepper).
var step_ticks := 1
var _state_tick := -1  # The tick the last step took everything here to.
## The shots flying here (weapons netcode).
var shots := ShotField.new(self)
## Server: the tachyon beams between nav beacons here (hyperspace only; NavBeacons).
var beams := TachyonBeams.new()
## Client: the sides that share a border in this zone (Borders.pairs), told by the server.
var borders: Array[Vector2i] = []
## A client's: every nav beacon it has been told of here, {ship ID: [place, halo]}. They don't
## move, and it needs those just left behind (_beacons).
var _beacons_seen := {}
var _currents: HyperspaceCurrents  # Made when first asked for, or the seed changed.

func _ready():
	if celestial_system_id != &"":
		var bodies := load(Content.path_of(celestial_system_id)) as CelestialSystem
		if bodies:
			ephemeris = Ephemeris.new(bodies)
			if ephemeris.valid:
				add_child(BodySurfaces.new(ephemeris))
		else:
			push_error("System %s: %s is not a CelestialSystem" % [name, celestial_system_id])
	# The sky is placed by $StarField itself (anchor_star "Ran", 1.058 AU out:
	# Epsilon 3's distance from Ran) once the star catalogue has loaded.
	var star_field := get_node_or_null(^"StarField")
	if star_field:
		star_field.eye_of = ZoneView.eye_of  # Nearer the ship's origin in a vortex's tunnel.
	if multiplayer.is_server():
		ship_scan_timer.wait_time = 0.5
		ship_scan_timer.autostart = true
		ship_scan_timer.timeout.connect(ship_scanner_check)
		crew_timer.wait_time = 1.0
		crew_timer.autostart = true
		crew_timer.timeout.connect(fill_consoles)
		add_child(crew_timer)
		add_child(ship_scan_timer)  # A Timer only runs inside the scene tree.


## Its name for players: display_name, else its star's (star_name), else its
## node's name capitalised.
func title() -> String:
	if display_name != "":
		return display_name
	return star_name if star_name != "" else String(name).capitalize()


## Whether this system's gate leads to a point of its own in hyperspace.
func has_hyperspace_point() -> bool:
	return hyperspace_point != NO_HYPERSPACE_POINT


## The [member ephemeris] clock at server tick [param tick] (fractional, such as
## Galaxy.shown_tick): seconds since the system's epoch, tick 0. Worked out from
## the tick, never summed from frame times, so every peer puts the bodies in the
## same place. TODO: a world clock offset once saves exist; until then orbits
## restart with the server.
static func seconds_at(tick: float) -> float:
	return tick * NetworkTime.ticktime


## How many ticks from [param tick] what [param node] is part of moves on by now: 1; in a
## system without a player several, on the first tick of each long step, and 0 on the
## others, when it does nothing (ZoneStepper). Whatever moves, or checks what
## moved, in on_tick asks this.
static func steps_at(node: Node, tick: int) -> int:
	var system := find_for(node)
	if system == null or system.step_ticks == 1:
		return 1
	return system.step_ticks if tick % system.step_ticks == 0 else 0


## Whether what is done every [param every] ticks (on multiples of it) falls due in the
## [param ticks] ticks from [param tick].
static func falls_due(tick: int, every: int, ticks: int) -> bool:
	return posmod(-tick, every) < ticks


## How far ahead of the clock (NetworkTime.tick) everything here is: 0, but after a long
## step until the clock has caught up. What goes by both a place here and the tick
## must allow for it: beside Babylon 5 a tick is 37.6 m.
func ticks_ahead() -> int:
	return clampi(_state_tick - NetworkTime.tick, 0, step_ticks) if step_ticks > 1 else 0


## Where what is at [param place] here belongs at the clock's tick: beside the same body, as it
## is now (ticks_ahead). For saves: a station loads where its body is at the saved tick.
func place_by_clock(place: Vector3) -> Vector3:
	if ticks_ahead() == 0 or ephemeris == null or not ephemeris.valid:
		return place
	var body := ephemeris.reference_body_at(place, seconds_at(_state_tick))
	return place + FrameShift.body_shift(ephemeris, body, _state_tick, NetworkTime.tick)


## The body something seen at [param place] now stays beside: the one "stopped"
## means there (Ephemeris.reference_body_at), or empty with no bodies. Keep a
## sighting as its offset from body_position, not as a point: stations and gates
## ride rails at kilometres a second.
func body_at(place: Vector3) -> StringName:
	if ephemeris == null or not ephemeris.valid:
		return &""
	return ephemeris.reference_body_at(place, seconds_at(NetworkTime.tick + ticks_ahead()))


## Where [param body] (body_at) is now, as what rides rails here is placed;
## zero for none, so an offset from it is then a point.
func body_position(body: StringName) -> Vector3:
	if body == &"" or ephemeris == null or not ephemeris.valid:
		return Vector3.ZERO
	return ephemeris.position_of(body, seconds_at(NetworkTime.tick + ticks_ahead()))


## Its velocity now, m/s; zero for none.
func body_velocity(body: StringName) -> Vector3:
	if body == &"" or ephemeris == null or not ephemeris.valid:
		return Vector3.ZERO
	return ephemeris.velocity_of(body, seconds_at(NetworkTime.tick + ticks_ahead()))


## How the medium moves at [param place] at [param seconds] (seconds_at), m/s:
## zero but in hyperspace, and by a nav beacon there.
func current_at(place: Vector3, seconds: float) -> Vector3:
	if currents_rms <= 0.0:
		return Vector3.ZERO
	var share := calm_at(place)
	return _world_currents().at(place, seconds) * share if share > 0.0 else Vector3.ZERO


## How much of the current there is at [param place], by the nav beacons this
## machine knows of here: 0 near one, 1 far from all (HyperspaceCurrents).
func calm_at(place: Vector3) -> float:
	var share := 1.0
	for beacon: Array in _beacons():
		share = minf(share, HyperspaceCurrents.share_at((beacon[0] as Vector3).distance_to(place)))
	return share


## Whether [param place] is in the halo of a nav beacon this machine knows of here.
func in_halo(place: Vector3) -> bool:
	return _beacons().any(func(beacon: Array) -> bool:
			return (beacon[0] as Vector3).distance_to(place) <= beacon[1])


## Whether flight assist can brake a ship at [param place] (autobreak_works, or a halo). The
## server and prediction replays ask for the place the ship was at in the tick they work out.
func autobreak_works_at(place: Vector3) -> bool:
	return autobreak_works or in_halo(place)


## Whether HUDs show how a ship at [param place] moves (velocity_shown, or a halo).
func velocity_shown_at(place: Vector3) -> bool:
	return velocity_shown or in_halo(place)


## The nav beacons this machine knows of here, as [place, halo]. The server has them all. A
## client loses one as its ship leaves its halo off the beam, while the current there is still
## partly calmed: it goes by where it last had it, or its prediction would be wrong all the way out.
func _beacons() -> Array:
	var here := {}
	for route: BeaconRoute in get_tree().get_nodes_in_group(BeaconRoute.GROUP):
		if route.object and route.object.get_viewport() == self:
			here[route.object.get_instance_id() if multiplayer.is_server() else route.object.ship_id] = \
					[route.object.global_position, route.object.tachyon_halo_m]
	if multiplayer.is_server():
		return here.values()
	_beacons_seen.merge(here, true)
	return _beacons_seen.values()


func _world_currents() -> HyperspaceCurrents:
	var galaxy := Galaxy.find_for(self)
	var world_seed := galaxy.state.world_seed if galaxy else 0
	if _currents == null or _currents.world_seed != world_seed:
		_currents = HyperspaceCurrents.new(world_seed, currents_rms)
	return _currents


## After this system's physics step for [param tick] (ZoneStepper): shots
## move on and, on the server, hit. The step took the ships to tick + 1, as
## rails (OrbitRails.transform_after) and shots (fired at a tick from the pose
## before its step) count it: so they are kept and hit at tick + 1. At tick
## they were a tick of their motion ahead of the shots, 37.7 m beside B5
## (frame run 2026-12-09). A long step (step_ticks) took them that many on.
func after_step(tick: int) -> void:
	_state_tick = tick + step_ticks
	shots.record_history(_state_tick, step_ticks)
	shots.step(_state_tick, step_ticks)
	if falls_due(tick, 300, step_ticks):  # Every 5 s at 60 Hz.
		var line := shots.report()
		if line:
			Log.log(["Shots in ", name, ": ", line], Log.MessageType.INFO)


func add_station(station: Ship):
	Log.detail(Log.Category.SHIPS, ["Adding station ", station, station.ship_id, " to system ", name], Log.MessageType.QUESTION)
	$ships.add_child(station, true)
	Log.log(["Added station ", station, station.ship_id, " to system ", name], Log.MessageType.SUCCESS)
	

func add_ship(ship: Ship):
	Log.detail(Log.Category.SHIPS, ["Adding ship ", ship, ship.ship_id, " to system ", name], Log.MessageType.QUESTION)
	$ships.add_child(ship, true)
	ship.owner = $ships
	Log.log(["Added ship ", ship, ship.ship_id, " to system ", name], Log.MessageType.SUCCESS)


## The System that [param node] is in, or null (not in a system yet).
static func find_for(node: Node) -> System:
	var n := node
	while n:
		if n is System:
			return n
		n = n.get_parent()
	return null


## Server: the way round big hulls for NPC pilots, made when first asked for.
var hull_avoidance: HullAvoidance:
	get:
		if hull_avoidance == null:
			hull_avoidance = HullAvoidance.new(self)
		return hull_avoidance


## Its ships (stations too), not other objects: for ship-only code (AI, docking,
## crew, spawn points).
func get_ships() -> Array[Ship]:
	var ships: Array[Ship] = []
	for node in $ships.get_children():
		if node is Ship:
			ships.append(node)
	return ships


## Everything in it: ships, and objects that aren't ships (a jump point). For
## what every object takes part in: fog of war, sensors, the HUD.
func get_objects() -> Array[SpaceObject]:
	var objects: Array[SpaceObject] = []
	for node in $ships.get_children():
		if node is SpaceObject:
			objects.append(node)
	return objects


## Server: puts [param object] (not a ship: add_ship) in this system, where the
## ships' spawner sends it to clients that know it. One without a world ID gets
## one (ghosts and contacts are keyed by it).
func add_object(object: SpaceObject) -> void:
	var galaxy := Galaxy.find_for(self)
	if object.ship_id == 0 and galaxy:
		object.ship_id = galaxy.ids.next_ship()
	$ships.add_child(object, true)
	object.owner = $ships


## Server: names of the ships here with launch bays on [param faction]'s side, or
## that it may start at besides (Faction.start_ids), where its players can spawn,
## full or not (SpawnService.spawn_points; a client is told of no others, netcode N5b2). TODO: inventory, hyperspace, generated deep-space
## systems.
func spawn_points_for(faction: Faction) -> Array:
	var names := []
	for ship in get_ships():
		if ship.has_spawn_points and not ship.is_queued_for_deletion() \
				and (_on_side(ship, faction) or ship.ship_id in faction.start_ids):
			names.append(String(ship.name))
	return names


## Server: where the crew of a destroyed ship respawn: a pilot's own air
## group's carrier when it is here and not hostile (a Jovian station's
## Earthforce pilots, owner 2026-12-22), else the nearest capital ship or station
## here on [param pilot]'s side (a player's: or that they may start at) to [param destroyed], not counting it, or null.
## [param destroyed] is still listed here: it is only queued for freeing. With
## [param to_dock] it is whole and goes there itself: only a carrier whose bays it fits.
func nearest_carrier_for(pilot: Character, destroyed: Ship, to_dock := false) -> Ship:
	if pilot.wing_carrier_id != 0:
		for target in get_ships():
			if target.ship_id == pilot.wing_carrier_id and takes_back(target, pilot, destroyed) \
					and (not to_dock or DockingPolicy.fits(target, destroyed)):
				return target
	return nearest_carrier_on_side(pilot.faction, destroyed, pilot.is_player(), to_dock)


## Server: whether [param target], here, may take in [param pilot], who lost
## [param destroyed]: a carrier or station they can fly again from, of their
## side, their own air group's if it isn't hostile, or for a player one they may start at.
static func takes_back(target: Ship, pilot: Character, destroyed: Ship) -> bool:
	if target == destroyed or target.is_queued_for_deletion() or pilot.faction == null \
			or not target.has_launch_bays():
		return false
	if pilot.wing_carrier_id != 0 and target.ship_id == pilot.wing_carrier_id:
		return not Hostility.hostile(pilot.faction, target.faction, target)
	return (target.is_capital or target.is_station) and (_on_side(target, pilot.faction)
			or (pilot.is_player() and target.ship_id in pilot.faction.start_ids))


## Server: the nearest capital ship or station here on [param faction]'s side
## to [param destroyed], not counting it, or null (nearest_carrier_for). Also
## where a destroyed carrier's wings go (SpawnService.on_ship_destroyed). For a player
## ([param for_player]), those their faction's players may start at count too.
## [param to_dock]: as for nearest_carrier_for.
func nearest_carrier_on_side(faction: Faction, destroyed: Ship, for_player := false, to_dock := false) -> Ship:
	if faction == null:
		return null
	var best: Ship = null
	var best_distance := INF
	for target in get_ships():
		if target == destroyed or target.is_queued_for_deletion() or not (target.is_capital or target.is_station):
			continue
		if not target.has_launch_bays():
			continue  # A freighter: nobody could fly again from there.
		if not (_on_side(target, faction) or (for_player and target.ship_id in faction.start_ids)):
			continue
		if to_dock and not DockingPolicy.fits(target, destroyed):
			continue
		var d := target.global_position.distance_to(destroyed.global_position)
		if d < best_distance:
			best_distance = d
			best = target
	return best


## Client: puts [param marker] (a lost contact, Galaxy._contact_lost) in this
## system, replacing any ghost of the same ship.
func add_ghost(marker: GhostMarker) -> void:
	var ghosts: Node = get_node_or_null("Ghosts")
	if ghosts == null:
		ghosts = Node3D.new()
		ghosts.name = "Ghosts"
		add_child(ghosts)
	var old := ghosts.get_node_or_null(NodePath(marker.name))
	if old:
		old.free()
	ghosts.add_child(marker)


## Whether [param ship] is on [param faction]'s side, as a place to start or
## come back to: its own faction or one above it, or a station of a faction
## below it (owner, 2026-12-22: the Sandbox's Earth Alliance players start at
## any station in the alliance), or the station a trading company is based at (Faction.base_id).
static func _on_side(ship: Ship, faction: Faction) -> bool:
	var side := ship.faction
	if side == null:
		return false
	return side == faction or faction.is_a_parent(side) or (ship.is_station and side.is_a_parent(faction)) \
			or (faction.is_company() and ship.ship_id == faction.base_id)


## Server: NPC crew aboard each ship here take its free consoles.
func fill_consoles() -> void:
	var galaxy := Galaxy.find_for(self)
	var board: ObjectiveBoard = galaxy.state.objectives if galaxy else null
	for ship in get_ships():
		if not ship.is_queued_for_deletion():
			CrewConsoles.fill(ship, board)


func ship_scanner_check():
	# Ships have sensors; anything may be detected.
	var objects := get_objects()
	for ship in get_ships():
		for other in objects:
			if ship != other:
				ship.sensor_check(other)
	# Only where there are beacons to find.
	if lost_after_seconds > 0.0 and objects.any(func(o: SpaceObject) -> bool: return o.tachyon_halo_m > 0.0):
		for ship in get_ships():
			if not ship.is_queued_for_deletion():
				ship.lost.update(lost_after_seconds)
