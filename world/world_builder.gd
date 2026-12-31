class_name WorldBuilder
extends RefCounted
## Server: builds a world into a Galaxy from where it starts: a scenario today,
## a versioned save later (both are meant to feed this one path). In order:
## check it, create its factions and ID counters, load every scene it needs,
## add its systems, place its ships and crews, then emit built.

## The world is in place: systems, ships and crews.
signal built()
## Cancelled (cancel), its scenes have now come in: nothing was built.
signal abandoned()

var _galaxy: Galaxy
var _scenario: Scenario
## The save it continues, or null: a new world.
var _saved: WorldSave.Saved
## The world was left while its scenes loaded (Galaxy.leave_world): build nothing.
var _cancelled := false
## Keeps the loaded scenes in Godot's cache until its records have been built
## into nodes from them (a SceneBatchLoader, or a dictionary of scenes).
var _scenes: Variant


func _init(galaxy: Galaxy) -> void:
	_galaxy = galaxy


## Starts building from [param scenario]. [param load_scenes] loads paths and
## then calls back with an object holding them in [code]scenes[/code] (path ->
## PackedScene): the loading screen, or load_now. Returns false, building
## nothing, when the scenario is invalid. [param saved]: the save this world
## continues (Galaxy.continue_world, which restored its records): its factions
## stand in for the scenario's, and no ID it handed out is handed out again.
func start_scenario(scenario: Scenario, load_scenes: Callable, saved: WorldSave.Saved = null) -> bool:
	var errors := ScenarioLoader.validate(scenario, Content.registry)
	if not errors.is_empty():
		Log.log(["Scenario ", scenario.resource_path, " is invalid: ", "; ".join(errors)],
				Log.MessageType.ERROR)
		return false
	_scenario = scenario
	_saved = saved
	var scenario_factions := ScenarioLoader.build_factions(scenario)
	if saved:
		_galaxy.factions = saved.factions
		saved.factions.copy_locks(scenario_factions)
		# Doctrine is AI configuration, not saved: the scenario's, by name.
		# Members and leaders are pilot IDs: kept with the saved crews (#39);
		# a save without objects (format 1) has the scenario's crews again,
		# who join as they spawn.
		for f in saved.factions.all():
			var theirs := scenario_factions.find_by_name(f.resource_name)
			if saved.objects == null:
				f.member_ids.clear()
				f.leader_id = theirs.leader_id if theirs else 0
			if theirs and theirs.doctrine:
				f.doctrine = theirs.doctrine
			if theirs:
				f.description = theirs.description  # Not saved either, nor the next eight.
				f.military = theirs.military
				f.starting_rank = theirs.starting_rank
				f.any_craft_rank = theirs.any_craft_rank
				f.merit_rules = theirs.merit_rules
				f.wing_rules = theirs.wing_rules
				f.track = theirs.track
				f.starts_with_own = theirs.starts_with_own
				f.first_steps = theirs.first_steps
	else:
		_galaxy.factions = scenario_factions
	# A new world's objects take IDs from 1; a continued one's keep theirs.
	# The save's counters are raised to once they're placed.
	_galaxy.ids = WorldIds.new()
	# A copy, as with doctrines: play never changes the scenario resource.
	_galaxy.spawns.rules = scenario.respawn.duplicate() if scenario.respawn else RespawnRules.new()
	_galaxy.spawns.players_pick_wing = scenario.players_pick_wing
	_galaxy.spawns.undercover_starts = scenario.undercover_starts
	# Every system and ship scene first, one a frame, so WorldSpawner later
	# instantiates from the cache instead of reading all the files in one frame.
	if Zones.HYPERSPACE in scenario.systems:
		StarCatalogs.request()  # Loads beside them: the systems' places in hyperspace.
	load_scenes.call(ScenarioLoader.scene_paths(scenario, Content.registry), _on_scenes_loaded)
	return true


## Loads [param paths] now, on this thread, then calls [param done]: for when
## no loading screen is there to spread it over frames (unit tests). Plain
## load(), not threaded requests, which can deadlock (SceneBatchLoader).
static func load_now(paths: PackedStringArray, done: Callable) -> void:
	var scenes := {}
	for path in paths:
		scenes[path] = load(path) as PackedScene
	done.call({"scenes": scenes})


## Stops the build: when its scenes come in, nothing is built and built isn't
## emitted (Galaxy.leave_world, while they load).
func cancel() -> void:
	_cancelled = true


func _on_scenes_loaded(batch: Variant) -> void:
	if _cancelled:
		abandoned.emit()
		return
	_scenes = batch
	var scenes: Dictionary = batch.scenes
	if _saved:
		# Back to the saved tick (continue_world set it before loading): ticks ran while
		# the scenes loaded, and would put what rides rails (placed by the clock) past
		# the ships (placed where the save has them), 46 m a tick at Babylon 5.
		WorldClock.set_tick(WorldClock.at_rate(_saved.tick, _saved.tickrate))
	var systems := {}
	for id in _scenario.systems:
		var scene := scenes.get(Content.path_of(id)) as PackedScene
		if scene == null:
			Log.log(["Scenario system ", id, " failed to load"], Log.MessageType.ERROR)
			continue
		var system: System = scene.instantiate()
		system.arena = system.arena or id in _scenario.arena_systems
		system.players_use_any_console = system.players_use_any_console or id in _scenario.any_console_systems
		var claimant := _galaxy.factions.find_by_name(_scenario.claimed_systems.get(id, ""))
		system.claimed_by_id = claimant.faction_id if claimant else FactionRegistry.NO_FACTION
		if Zones.HYPERSPACE in _scenario.systems:
			system.hyperspace_point = hyperspace_point_of(_scenario, id, system.star_name)
		_galaxy.zones.add_system(system)
		systems[id] = system
	# Scenario (or save) -> records -> nodes.
	var from_save := _saved != null and _saved.objects != null
	var records: Array[ObjectRecord] = _saved.objects.records if from_save \
			else ScenarioLoader.to_records(_scenario, Content.registry, _galaxy.factions, _galaxy.ids,
					WorldSpawner.ephemerides_of(systems))
	# Ships kept in hangars aren't built: they go back in their hangars as records (#45).
	var stowed: Array[ObjectRecord] = []
	if from_save:
		_turn_as_scenario(records)
		stowed.assign(records.filter(func(r: ObjectRecord) -> bool: return r.stowed != null))
	var flying: Array[ObjectRecord] = []
	flying.assign(records.filter(func(r: ObjectRecord) -> bool: return r.stowed == null))
	var placed := WorldSpawner.spawn_all(flying, systems, Content.registry, _galaxy.factions,
			_galaxy.multiplayer.get_unique_id(), _galaxy.state.air_groups)
	var by_id := {}
	for object in placed:
		by_id[object.ship_id] = object
	var put := ShipStorage.put_all(stowed, by_id)
	# A save that knew a carrier's hangars has its ships; anything else is stocked as new.
	var saved_hangars := {}
	if from_save:
		for r in records:
			if r.hangars != null:
				saved_hangars[r.object_id] = true
	_stock_hangars(placed, saved_hangars)
	_set_up_companies(placed, saved_hangars)
	_set_up_starts(placed)
	if from_save:
		_saved.objects.note_built(placed, put)
		_saved.objects.records.clear()  # Built: the nodes hold them now.
	DockingPolicy.hold_at_docks(placed, NetworkTime.tick)
	_galaxy.saver.objects = _saved.objects if from_save else ObjectSave.new()
	_galaxy.saver.journal = PlayerJournal.new()
	var back: Array[Character] = []
	if _saved:
		back = _galaxy.saver.journal.restore(_galaxy, _saved.journal)  # Player characters, away (#41).
		_galaxy.absent.watch(back, NetworkTime.tick)
	if _saved:
		_galaxy.ids.raise_to(_saved.ids)
		_galaxy.merit.world_loaded()
		_galaxy.led_wings.world_loaded()
	_set_up_economy(placed)
	for character in back:
		# One who joined after the save has no wallet in it; anyone else keeps theirs.
		_galaxy.spawns.open_wallet(character.get_player_id())
	_galaxy.charts.m_per_ly = _scenario.hyperspace_m_per_ly if _scenario.hyperspace_m_per_ly > 0.0 else NavCharts.M_PER_LY
	NavBeacons.place_all(_galaxy)  # At the systems' points in hyperspace.
	if _scenario.waves:
		# A copy: play (and tests) never change the scenario resource. Set up
		# while the loaded scenes are cached: it keeps its ships' scenes.
		var director := WaveDirector.new()
		director.name = "WaveDirector"
		director.setup(_galaxy, _scenario.waves.duplicate(), NetworkTime.tick)
		_galaxy.waves = director
		_galaxy.add_child(director)
	if not _scenario.arrivals.is_empty():
		var arrivals := ShipArrivals.new()
		arrivals.setup(_galaxy, _scenario, NetworkTime.tick)  # Keeps its ships' scenes, as above.
		_galaxy.arrivals = arrivals
		_galaxy.add_child(arrivals)
	_scenes = null  # Placed ships (and the wave director) hold their own references now.
	built.emit()


## Gives what rides rails in [param records] from a save that didn't keep its
## turn (before format 7) the one the scenario places it with.
func _turn_as_scenario(records: Array[ObjectRecord]) -> void:
	for r in records:
		if r.rails == null or r.rails.turn != null:
			continue
		var i := r.object_id - 1  # As in _set_up_economy.
		if i < _scenario.ships.size() and _scenario.ships[i].content_id == r.content_id:
			r.rails.turn = Quaternion.from_euler(_scenario.ships[i].rotation_degrees * PI / 180.0)


## Bases the scenario's trading companies (ScenarioFaction.based_at) at their stations, on every
## boot, and puts their ships there unless [param saved_hangars] says a save already knew it.
func _set_up_companies(placed: Array[SpaceObject], saved_hangars: Dictionary) -> void:
	for entry in _scenario.factions:
		var company := _galaxy.factions.find_by_name(entry.name) if entry.based_at else null
		if company == null:
			continue
		for i in _scenario.ships.size():
			if _scenario.ships[i].ship_name != entry.based_at:
				continue
			for object in placed:
				if object.ship_id != i + 1 or not _has_scene_of(object, _scenario.ships[i]):
					continue
				company.base_id = object.ship_id
				for id in entry.fleet:
					company.fleet_size += entry.fleet[id]
				if not saved_hangars.has(object.ship_id):
					_put_in_hangars(object, entry.fleet, func(record: ObjectRecord) -> void:
							record.faction_id = company.faction_id
							record.ownership = ShipOwnership.for_faction(company.faction_id, object.ship_id))


## Notes the other sides' stations where factions' players may start (ScenarioFaction.starts_at),
## on every boot. One a saved world lacks isn't offered.
func _set_up_starts(placed: Array[SpaceObject]) -> void:
	for entry in _scenario.factions:
		var faction := _galaxy.factions.find_by_name(entry.name)
		if faction == null:
			continue  # Not in this save.
		for i in _scenario.ships.size():
			if _scenario.ships[i].ship_name not in entry.starts_at:
				continue
			for object in placed:
				if object.ship_id == i + 1 and _has_scene_of(object, _scenario.ships[i]):
					faction.start_ids.append(object.ship_id)


## Stocks the hangars of the scenario's ships, unless [param saved_hangars]
## (object ID -> true) says a save already knew them.
func _stock_hangars(placed: Array[SpaceObject], saved_hangars: Dictionary) -> void:
	for i in _scenario.ships.size():
		if saved_hangars.has(i + 1):
			continue
		for object in placed:
			if object.ship_id == i + 1 and _has_scene_of(object, _scenario.ships[i]):
				_stock(_galaxy, _scenario.ships[i], object)


## Puts [param entry]'s hangar_stock into [param object]'s hangars (each ship
## into the first that takes its type and has room). Stocked ships have no ID
## until saved or flown, as a scene's own stock (ShipStorage.number_stored).
static func _stock(galaxy: Galaxy, entry: ScenarioShip, object: SpaceObject) -> void:
	_put_in_hangars(object, entry.hangar_stock, func(record: ObjectRecord) -> void:
			var cover := galaxy.factions.find_by_name(entry.hangar_covers.get(record.content_id, ""))
			if cover:
				record.transponder = ObjectRecord.Cover.new()
				record.transponder.faction_id = cover.faction_id)


## Puts new ships, [param stock] (content ID: count), into [param object]'s hangars, each
## [param finished] first.
static func _put_in_hangars(object: SpaceObject, stock: Dictionary[StringName, int], finished: Callable) -> void:
	if stock.is_empty():
		return
	var hangars := ShipStorage.all_of(object)
	if hangars.is_empty():
		Log.log([object.name, " has no hangar for its stock"], Log.MessageType.WARNING)
		return
	for id in stock:
		for n in stock[id]:
			var into: ShipStorage = null
			for h in hangars:
				if h.takes_id(id) and h.spaces_used() < h.capacity:
					into = h
					break
			if into == null:
				Log.log([object.name, "'s hangars are full: ", id, " left out"], Log.MessageType.WARNING)
				break
			var record := ObjectRecord.new()
			record.kind = &"ship"
			record.content_id = id
			finished.call(record)
			into.put(record)


## Server: builds one more ship of [param scenario] into [param galaxy]'s world
## in play (ShipArrivals), from [param entry] as its own ships were: crew,
## hangar stock, funds, supplies. Named [param ship_name], at rest at
## [param at] in the entry's system. Null (logged) when it can't be built.
static func place_arrival(galaxy: Galaxy, scenario: Scenario, entry: ScenarioShip, ship_name: String,
		at: Vector3, tick: int) -> Ship:
	var system := galaxy.zones.system_for_content(entry.system)
	if system == null:
		Log.log(["No system ", entry.system, " for ", ship_name], Log.MessageType.ERROR)
		return null
	var record := ScenarioLoader.entry_record(entry, Content.registry, galaxy.factions, galaxy.ids, {}, tick)
	record.name = ship_name
	record.motion.position = at
	var ship := WorldSpawner.spawn(record, system, Content.registry, galaxy.factions,
			galaxy.multiplayer.get_unique_id(), galaxy.state.air_groups) as Ship
	if ship == null:
		return null
	_stock(galaxy, entry, ship)
	_set_up_entry(galaxy, scenario, entry, ship)
	galaxy.life_support.provision(ship)
	RepairParts.provision(ship)
	return ship


## Whether [param object] is one of [param entry]'s kind, whichever of them it
## is: the same scene, in the same faction.
static func is_like(object: SpaceObject, entry: ScenarioShip) -> bool:
	return object.faction != null and object.faction.resource_name == entry.faction and _has_scene_of(object, entry)


static func _has_scene_of(object: SpaceObject, entry: ScenarioShip) -> bool:
	return ResourceUID.ensure_path(object.scene_file_path) == ResourceUID.ensure_path(Content.path_of(entry.content_id))


## The scenario's money and markets. Accounts open with starting money once, so a
## continued world keeps the balances and spending rules it saved. Markets want
## what the scenario says, now as before; its stock goes only into a hold the
## save didn't have (Market.open).
func _set_up_economy(placed: Array[SpaceObject]) -> void:
	var economy := _galaxy.state.economy
	_galaxy.spawns.starting_money = _scenario.starting_money
	for entry in _scenario.factions:
		var faction := _galaxy.factions.find_by_name(entry.name)
		if faction == null:
			continue
		if not economy.has_trade_terms(faction):  # A save from before them too (format 18).
			economy.set_trade_terms(faction, entry.profit_share, entry.seller_cut, entry.cargo_limit)
		if economy.ledger.has_account(Account.Owner.FACTION, faction.faction_id):
			continue  # Its saved money, and the rules it has now.
		economy.ledger.open_with(Account.Owner.FACTION, faction.faction_id, entry.starting_money)
		if entry.spend_min_rank >= 0:
			economy.set_spending_rules(faction, entry.spend_min_rank, entry.spend_allowance,
					entry.spend_approval_over)
	for entry in _scenario.factions:  # Once every treasury is open: one may give to another.
		var faction := _galaxy.factions.find_by_name(entry.name)
		if faction:
			economy.open_stipend(faction, entry.stipend, _galaxy.factions.find_by_name(entry.stipend_from)
					if entry.stipend_from else null, _galaxy.factions)
	for object in placed:
		# to_records hands out IDs in the scenario's order from 1, and saves keep them.
		# Its scene too: the scenario may have been edited since the save.
		var i := object.ship_id - 1
		if i >= 0 and i < _scenario.ships.size() and _has_scene_of(object, _scenario.ships[i]):
			_set_up_entry(_galaxy, _scenario, _scenario.ships[i], object)
			continue
		for arrival in _scenario.arrivals:  # One that came in play, back from a save (ShipArrivals).
			if is_like(object, arrival.ship):
				_set_up_entry(_galaxy, _scenario, arrival.ship, object)
				break
	for object in placed:
		_galaxy.life_support.provision(object)  # After the scenario's own stock and targets.
		RepairParts.provision(object)


## What [param entry] of [param scenario] says of [param object]'s trade, on
## every boot: its fund (opened once), market, recipes, and the stock it won't
## sell (ScenarioShip.keep_in_stock, ShipSales). Whether players start there too.
static func _set_up_entry(galaxy: Galaxy, scenario: Scenario, entry: ScenarioShip, object: SpaceObject) -> void:
	var economy := galaxy.state.economy
	if object is Ship:
		(object as Ship).keep_in_stock = entry.keep_in_stock.duplicate()
		if not entry.player_starts:
			(object as Ship).has_spawn_points = false
	if entry.market_targets.is_empty() and entry.operating_funds == 0 and entry.production_recipes.is_empty() \
			and entry.economy_body == &"":
		return
	economy.ledger.open_with(Account.Owner.STATION, object.ship_id, entry.operating_funds,
			Account.FUND_OPERATING)
	var market := object.get_component(Market) as Market
	if market == null and entry.economy_body != &"":
		Log.log([object.name, " trades for ", entry.economy_body, " but has no market"], Log.MessageType.WARNING)
	if market:
		var targets := entry.market_targets.duplicate()
		if entry.other_goods_target > 0:
			for id in Content.registry.ids(&"good"):
				if not targets.has(id):
					targets[id] = entry.other_goods_target
		market.open(targets, entry.market_stock)
		market.timed_freight = entry.timed_freight
		market.kept_credits = entry.kept_credits
		market.grant_from = entry.grant_from
		market.grant_credits = entry.grant_credits
		var body := _body_economy(scenario, entry.economy_body)
		if body:
			body = body.with_people(object.civilian_population)
			market.planet = PlanetMarket.new(body, market)
			market.planet.open()
	# After the records: a saved cycle of the same recipe carries on.
	var modules := object.get_components(Production)
	for m in modules.size():
		(modules[m] as Production).set_recipe(
				entry.production_recipes[m] if m < entry.production_recipes.size() else &"")
	if entry.production_recipes.size() > modules.size():
		Log.log([object.name, " has ", modules.size(), " production modules for ",
				entry.production_recipes.size(), " recipes"], Log.MessageType.WARNING)


## [param scenario]'s economy of body [param id], or null (none, or empty id).
static func _body_economy(scenario: Scenario, id: StringName) -> BodyEconomy:
	if id == &"":
		return null
	for body in scenario.bodies:
		if body.body_id == id:
			return body
	return null


## Where system [param id], round star [param star], is in hyperspace: where
## [param scenario] puts it by hand, else its star's place in the catalogue.
static func hyperspace_point_of(scenario: Scenario, id: StringName, star: String) -> Vector3:
	if scenario.hyperspace_points.has(id):
		return scenario.hyperspace_points[id]
	return StarPlaces.point_for(star, scenario.hyperspace_m_per_ly)
