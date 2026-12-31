class_name EconomyTick
extends Node
## The economy's clock (economy slice 4, #32; owner, 2026-12-18): server only,
## apart from netfox's 60 Hz simulation and physics. Each zone (star system)
## runs once a minute of game time on its own staggered timer, so their work and
## the market updates it causes are spread over the minute: with n zones, the
## i-th by name runs at ticks i x period / n past each minute. A zone added or
## gone moves the later ones' slots: in that minute one may run twice or wait
## up to a minute more (zones change rarely).
##
## Game time is netfox's tick (WorldClock), so it needs no state of its own:
## - EmptyPause stops the tick (and this node's frames, which pause with the
##   tree), and puts it back where it stopped: nothing is caught up.
## - A save carries the tick on, so a loaded world keeps its timers.
## - A tick that jumps (a frozen machine, a load) runs each zone once at most.
## It never runs while a world is being built, loaded or taken down
## (Galaxy.has_world), and starts counting afresh when one is there again.
##
## A zone's run: its stations' Production, then on the hour their planets' batches
## of goods (Market.planet, slice 5), then zone_ticked, the place for
## the rest of a zone's economy (life support, LifeSupport; hangar replacements
## and repairs, #48). The
## whole world's run, at offset 0: connected players' online service each
## minute (Economy.add_service), objectives past their time
## (ObjectiveBoard.expire), and faction budgets (Economy.run_period)
## every minutes_per_budget minutes.

## Server, once a minute of game time for each zone, after its stations'
## production, with the game seconds that passed: the hook for the rest of a
## zone's economy (hangar replacements and repairs charged to their home base,
## #48).
signal zone_ticked(zone: Node, seconds: float)

## Ticks in an economy minute; 0: a minute at netfox's tickrate.
var period_ticks := 0
## Economy minutes between faction budget periods (stipends, tax, fresh
## allowances: Economy.run_period). A placeholder: an hour of play.
var minutes_per_budget := 60
## The world whose economy it runs; null: its Galaxy's. Tests set their own.
var world: WorldState:
	get:
		if world == null and _galaxy:
			return _galaxy.state
		return world
## The zones it runs: func() -> Array[Node], each with get_objects() (System).
## Default: its Galaxy's. Tests set their own.
var zones_of: Callable
## The player characters connected now: func() -> Array[Character]. Default:
## a sweep of its Galaxy's zones. Tests set their own.
var online_characters: Callable

## The slot being run: the tick it was due at, not the few ticks later it ran, so
## a zone's runs are exactly a period apart (LifeSupport measures time by it).
var slot_tick := 0

var _galaxy: Galaxy
## The last tick it looked at; -1: none (starts counting at the next).
var _last_tick := -1


func _init(galaxy: Galaxy) -> void:
	name = "EconomyTick"
	_galaxy = galaxy
	if galaxy:
		zones_of = func() -> Array[Node]:
			var out: Array[Node] = []
			out.assign(galaxy.zones.systems())
			return out
		online_characters = _connected_players


## Whether a multiple of [param hours] of game time ended in the [param seconds] up to
## slot_tick: for what a zone does every so many hours (StationGrants). From the
## world's own time, so it needs nothing saved.
func hours_passed(hours: float, seconds: float) -> bool:
	var every := roundi(hours * 3600.0 * NetworkTime.tickrate)
	return slot_tick / every > (slot_tick - roundi(seconds * NetworkTime.tickrate)) / every


func _process(_delta: float) -> void:
	if should_run():
		advance_to(NetworkTime.tick)
	else:
		_last_tick = -1


## Whether it runs now: on the server, in a world that is built and not being
## taken down.
func should_run() -> bool:
	return _is_server() and _galaxy != null and _galaxy.has_world()


## Server: game time is now [param tick]. Runs every zone whose slot came
## since the last tick it saw (each once at most), then the world's.
func advance_to(tick: int) -> void:
	if not _is_server():
		return
	if _last_tick < 0 or tick < _last_tick:
		_last_tick = tick  # A new world, or a tick put back: count from here.
		return
	if tick == _last_tick:
		return
	var period := _period()
	var since := maxi(_last_tick + 1, tick - period + 1)  # One period at most: no catch-up.
	_last_tick = tick
	var seconds := float(period) / NetworkTime.tickrate
	if _due(0, since, tick, period):
		_run_world(seconds, since, tick, period)
	var zones: Array[Node] = []
	zones.assign(zones_of.call())
	zones.sort_custom(func(a: Node, b: Node) -> bool: return String(a.name) < String(b.name))
	for i in zones.size():
		var offset := i * period / zones.size()
		if _due(offset, since, tick, period):
			slot_tick = _next_slot(offset, since, period)
			_run_zone(zones[i], seconds)


## Whether a slot [param offset] ticks past each period falls in [param from]..[param to].
static func _due(offset: int, from: int, to: int, period: int) -> bool:
	return _next_slot(offset, from, period) <= to


## The first slot [param offset] ticks past a period at or after [param from].
static func _next_slot(offset: int, from: int, period: int) -> int:
	return from + posmod(offset - from, period)


func _run_zone(zone: Node, seconds: float) -> void:
	if zone.has_method(&"get_objects"):
		for object: SpaceObject in zone.get_objects():
			var modules := object.get_components(Production)
			if not modules.is_empty():
				var worked := seconds * LifeSupport.work_rate(object)  # Short of supplies: slower.
				for p in modules:
					(p as Production).run(worked)
			var market := object.get_component(Market) as Market
			if market and market.planet:
				if hours_passed(PlanetMarket.HOURS, seconds):
					market.planet.run_batch()  # After production: its people use what the recipe made.
	zone_ticked.emit(zone, seconds)


func _run_world(seconds: float, from: int, to: int, period: int) -> void:
	var economy := world.economy
	world.objectives.expire(to)  # Returns their rewards from escrow.
	for c: Character in online_characters.call():
		economy.add_service(c, roundi(seconds))
	if minutes_per_budget > 0 and _due(0, from, to, period * minutes_per_budget):
		economy.run_period(world.factions, CargoPayers.tied_up(_galaxy) if _galaxy else null)


func _period() -> int:
	return period_ticks if period_ticks > 0 else 60 * NetworkTime.tickrate


## Player characters whose players are connected, in any zone.
func _connected_players() -> Array[Character]:
	var out: Array[Character] = []
	for node in _galaxy.zones.find_children("*", "", true, false):
		var c := node as Character
		if c and c.is_player() and c.player_connected and not c.is_queued_for_deletion():
			out.append(c)
	return out


func _is_server() -> bool:
	return not is_inside_tree() or not multiplayer.has_multiplayer_peer() or multiplayer.is_server()
