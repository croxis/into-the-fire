class_name ShipArrivals
extends Node
## Server: brings a scenario's recurring ships (Scenario.arrivals) into a world
## in play: the Sandbox's Raider carrier every hour (#60). When and where is
## decided here; WorldBuilder.place_arrival builds the ship, as it built the
## scenario's own.
##
## Made by WorldBuilder when the scenario has any (Galaxy.arrivals). It counts
## the server's ticks (after_tick), which stop while the server is paused
## (EmptyPause) and go on from a save. Its state is WorldState.arrivals.

## No nearer than this to another ship, metres.
const CLEAR_OF_SHIPS := 2000.0
## It weighs this many random spots and takes the one farthest from any ship, so
## that they spread out and seldom appear beside a player.
const SPOTS := 16
## Random places tried to find those.
const TRIES := 200
## How long it waits after finding no spot at all.
const RETRY_SECONDS := 60.0

const KeepOffBeacons := preload("res://ai/tasks/crew/keep_off_beacons.gd")

## A ship has come.
signal arrived(ship: Ship)

## Copies: play (and tests) never change the scenario resource.
var rules: Array[ScenarioArrival] = []
var _galaxy: Galaxy
var _scenario: Scenario
var _rng := RandomNumberGenerator.new()
## Their ships' scenes, kept loaded so an arrival doesn't read files.
var _scenes: Array[PackedScene] = []


## [param tick]: now. A clock the world has goes on (a save's); a new world's,
## or a save's from before there was one, starts a whole interval from now.
func setup(galaxy: Galaxy, scenario: Scenario, tick: int) -> void:
	name = "ShipArrivals"
	_galaxy = galaxy
	_scenario = scenario
	var clocks := galaxy.state.arrivals
	for rule in scenario.arrivals:
		rules.append(rule.duplicate())
		_scenes.append(Content.registry.load_scene(rule.ship.content_id))
		var latest := tick + _ticks(rule.every_seconds)
		if clocks.has(rule.name):
			# The scenario may have a shorter interval now than when it was saved.
			clocks[rule.name].next_tick = mini(clocks[rule.name].next_tick, latest)
		else:
			clocks[rule.name] = ArrivalClock.new(latest)


func _ready() -> void:
	NetworkTime.after_tick.connect(_after_tick)


func _exit_tree() -> void:
	if NetworkTime.after_tick.is_connected(_after_tick):
		NetworkTime.after_tick.disconnect(_after_tick)
	if _galaxy and _galaxy.arrivals == self:
		_galaxy.arrivals = null


func _after_tick(_dt: float, tick: int) -> void:
	# has_world: not while its scenes load, nor while it is taken down.
	if is_inside_tree() and multiplayer.has_multiplayer_peer() and multiplayer.is_server() \
			and _galaxy.has_world():
		server_tick(tick)


## Server, each tick: brings what is due.
func server_tick(tick: int) -> void:
	for rule in rules:
		var clock := _galaxy.state.arrivals[rule.name]
		if tick < clock.next_tick:
			continue
		# From when it was due, so a late tick doesn't shift the ones after.
		clock.next_tick += _ticks(rule.every_seconds)
		if clock.next_tick <= tick:  # Whole intervals late: one ship, not one for each.
			clock.next_tick = tick + _ticks(rule.every_seconds)
		if rule.limit > 0 and count(rule) >= rule.limit:
			continue
		if _galaxy.factions.find_by_name(rule.ship.faction) == null:
			Log.log(["Arrivals: no faction ", rule.ship.faction, " in this world for ", rule.name],
					Log.MessageType.WARNING)
			continue
		var at := find_spot(rule)
		if not at.is_finite():
			Log.log(["Arrivals: nowhere to put ", rule.name, " now; trying again"], Log.MessageType.WARNING)
			clock.next_tick = tick + _ticks(RETRY_SECONDS)
			continue
		var ship := WorldBuilder.place_arrival(_galaxy, _scenario, rule.ship, _next_name(rule), at, tick)
		if ship == null:
			continue  # Logged there.
		clock.made += 1
		Log.log([ship.name, " (", ship.ship_id, ") arrives: ", rule.name, ", ", count(rule), " now"],
				Log.MessageType.INFO)
		arrived.emit(ship)
		_galaxy.happenings.ship_arrived.emit(ship.ship_id, String(ship.get_current_system().name))


## How many ships of [param rule]'s type its faction has now, in every system.
func count(rule: ScenarioArrival) -> int:
	var n := 0
	for system in _galaxy.zones.systems():
		for ship in system.get_ships():
			if not ship.is_queued_for_deletion() and WorldBuilder.is_like(ship, rule.ship):
				n += 1
	return n


## The next ship to come that [param faction]'s players could start aboard: {"name": what comes,
## "seconds": game time until then}, or {}: none is due.
func next_for(faction: Faction) -> Dictionary:
	var next := {}
	for rule in rules:
		if rule.ship.faction != faction.resource_name or not rule.ship.player_starts \
				or (rule.limit > 0 and count(rule) >= rule.limit):
			continue
		var seconds := maxf(0.0, (_galaxy.state.arrivals[rule.name].next_tick - NetworkTime.tick) * NetworkTime.ticktime)
		if next.is_empty() or seconds < next.seconds:
			next = {"name": rule.name, "seconds": seconds}
	return next


## A random place for [param rule]'s next ship, or Vector3.INF when there is
## none: its beam_distance off a beam and no nearer any other, where its
## helmsman will hold it (KeepOffBeacons: far enough from the beacons that its
## fighters can open their gates), and clear of other ships.
func find_spot(rule: ScenarioArrival) -> Vector3:
	var system := _galaxy.zones.system_for_content(rule.ship.system)
	var beams := system.beams.list() if system else []
	if beams.is_empty():
		return Vector3.INF
	var best := Vector3.INF
	var best_gap := CLEAR_OF_SHIPS
	var found := 0
	for i in TRIES:
		var beam: Array = beams[_rng.randi_range(0, beams.size() - 1)]
		if not is_instance_valid(beam[0]) or not is_instance_valid(beam[1]):
			continue
		var from: Vector3 = beam[0].global_position
		var way: Vector3 = beam[1].global_position - from
		var along := way.normalized()
		var across := along.cross(Vector3.RIGHT if absf(along.y) > 0.9 else Vector3.UP).normalized()
		var at := from + way * _rng.randf() + across.rotated(along, _rng.randf() * TAU) * rule.beam_distance
		if system.beams.distance_from(at) < rule.beam_distance - 1.0 \
				or KeepOffBeacons.clear_of_beacons(at, system) != at:
			continue
		var gap := INF
		for ship in system.get_ships():
			gap = minf(gap, ship.global_position.distance_to(at))
		if gap > best_gap:
			best = at
			best_gap = gap
		found += 1
		if found == SPOTS:
			break
	return best


## "Raider Carrier 2" for the first to come, when the world started with a
## "Raider Carrier". Counted, not looked up: a lost ship's name isn't reused.
func _next_name(rule: ScenarioArrival) -> String:
	var number := _galaxy.state.arrivals[rule.name].made + 1
	for entry in _scenario.ships:
		if entry.ship_name == rule.ship.ship_name:
			number += 1
	return "%s %d" % [rule.ship.ship_name, number]


static func _ticks(seconds: float) -> int:
	return maxi(1, roundi(seconds / NetworkTime.ticktime))
