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
## nothing, when the scenario is invalid.
func start_scenario(scenario: Scenario, load_scenes: Callable) -> bool:
	var errors := ScenarioLoader.validate(scenario, Content.registry)
	if not errors.is_empty():
		Log.log(["Scenario ", scenario.resource_path, " is invalid: ", "; ".join(errors)],
				Log.MessageType.ERROR)
		return false
	_scenario = scenario
	_galaxy.factions = ScenarioLoader.build_factions(scenario)
	_galaxy.ids = WorldIds.new()
	# A copy, as with doctrines: play never changes the scenario resource.
	_galaxy.spawns.rules = scenario.respawn.duplicate() if scenario.respawn else RespawnRules.new()
	_galaxy.spawns.players_pick_wing = scenario.players_pick_wing
	# Every system and ship scene first, on a worker thread, so WorldSpawner
	# later instantiates from the cache instead of reading files on this thread.
	if Zones.HYPERSPACE in scenario.systems:
		StarCatalogs.request()  # Loads beside them: the systems' places in hyperspace.
	load_scenes.call(ScenarioLoader.scene_paths(scenario, Content.registry), _on_scenes_loaded)
	return true


## Loads [param paths] now, on this thread, then calls [param done]: for when
## no loading screen is there to do it in the background (unit tests). Plain
## load(), not threaded requests waited on, which can deadlock this thread.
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
	var systems := {}
	for id in _scenario.systems:
		var scene := scenes.get(Content.path_of(id)) as PackedScene
		if scene == null:
			Log.log(["Scenario system ", id, " failed to load"], Log.MessageType.ERROR)
			continue
		var system: System = scene.instantiate()
		system.arena = system.arena or id in _scenario.arena_systems
		system.players_use_any_console = system.players_use_any_console or id in _scenario.any_console_systems
		if Zones.HYPERSPACE in _scenario.systems:
			system.hyperspace_point = hyperspace_point_of(_scenario, id, system.star_name)
		_galaxy.zones.add_system(system)
		systems[id] = system
	# Scenario -> records -> nodes: a save's records will take the same last step.
	var records := ScenarioLoader.to_records(_scenario, Content.registry, _galaxy.factions, _galaxy.ids,
			WorldSpawner.ephemerides_of(systems))
	WorldSpawner.spawn_all(records, systems, Content.registry, _galaxy.factions,
			_galaxy.multiplayer.get_unique_id(), _galaxy.state.air_groups)
	NavBeacons.place_all(_galaxy)  # At the systems' points in hyperspace.
	if _scenario.waves:
		# A copy: play (and tests) never change the scenario resource. Set up
		# while the loaded scenes are cached: it keeps its ships' scenes.
		var director := WaveDirector.new()
		director.name = "WaveDirector"
		director.setup(_galaxy, _scenario.waves.duplicate(), NetworkTime.tick)
		_galaxy.waves = director
		_galaxy.add_child(director)
	_scenes = null  # Placed ships (and the wave director) hold their own references now.
	built.emit()


## Where system [param id], round star [param star], is in hyperspace: where
## [param scenario] puts it by hand, else its star's place in the catalogue.
static func hyperspace_point_of(scenario: Scenario, id: StringName, star: String) -> Vector3:
	if scenario.hyperspace_points.has(id):
		return scenario.hyperspace_points[id]
	return StarPlaces.point_for(star, scenario.hyperspace_m_per_ly)
