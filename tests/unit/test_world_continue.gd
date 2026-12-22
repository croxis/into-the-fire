extends GutTest
## Saves slices 3 and 4 (#38, #39): a server continues its world from its
## save. The world's records come back (factions, logins, game time, ID
## counters), and so do its objects, with their components and crews.

const Ticks := preload("res://tests/unit/ticks.gd")

var store: SaveStore


## A scenario update: a Starfury parked off Babylon 5, added to worlds that
## started before it (#40).
class AddParkedStarfury:
	extends ContentMigration

	var runs := 0
	var content_id := &"b5:aurora_starfury"

	func _init() -> void:
		id = &"test:parked_starfury"

	func migrate(world: WorldSave.Saved) -> void:
		runs += 1
		var ship := ObjectRecord.new()
		ship.object_id = world.ids.next_ship()
		ship.kind = &"ship"
		ship.content_id = content_id
		ship.name = "Parked"
		ship.system = &"b5:ran"
		ship.motion = ObjectRecord.Motion.new()
		ship.motion.position = Vector3(500, 0, 500)
		add_object(world, ship)


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)


func after_each() -> void:
	store.close()
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _galaxy() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	return galaxy


## A sandbox world played a while, saved at tick 5000; then taken down.
func _save_a_played_world() -> Dictionary:
	var first := _galaxy()
	assert_true(first.start_new_world())
	var ea := first.factions.find_by_name("Earth Alliance")
	ea.leader_id = 77
	ea.member_ids.append(999)  # A pilot of this run: gone after the restart.
	ea.accept_players = not ea.accept_players
	var raiders := first.factions.create("Raiders of Ran")
	first.state.players.log_in("Ivanova", "secret")
	for i in 50:
		first.ids.next_ship()
	first.state.objectives.post(Objective.Type.CUSTOM, 0, ea.faction_id, 1, {}, "Saved order")
	var before := {"ids": first.ids.to_data(), "factions": first.factions.size(), "raiders": raiders.faction_id,
			"accept_players": ea.accept_players}
	assert_eq(WorldSave.save(first, store, 5000), OK)
	remove_child(first)
	first.free()
	return before


func test_a_continued_world_keeps_its_factions_logins_and_counters() -> void:
	var before := _save_a_played_world()
	var galaxy := _galaxy()
	watch_signals(galaxy)
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	assert_signal_emitted(galaxy, "world_built")
	assert_eq(galaxy.factions.find_by_name("Earth Alliance").accept_players, before.accept_players,
			"faction changes kept")
	assert_eq(galaxy.factions.size(), before.factions, "a faction made in play kept")
	assert_eq(galaxy.factions.find_by_name("Raiders of Ran").faction_id, before.raiders)
	assert_eq(galaxy.state.players.log_in("Ivanova", "secret"), 1, "the login kept its player ID")
	assert_eq(galaxy.state.players.log_in("Ivanova", "guess"), PlayerRecords.REFUSED)
	assert_gt(galaxy.zones.systems().size(), 0, "its scenario's systems")
	var next_ship := galaxy.ids.next_ship()
	assert_true(next_ship >= int(before.ids.ship), "no ship ID handed out twice")


func test_a_continued_world_goes_on_from_its_game_time() -> void:
	_save_a_played_world()
	var galaxy := _galaxy()
	galaxy.continue_world(WorldSave.load_from(store))
	assert_eq(NetworkTime.tick, 5000, "the clock goes on from the save")


func test_ships_come_back_where_they_were_from_a_station_on_rails_however_long_loading_takes() -> void:
	# Babylon 5 moves about 46 m a tick on its rails; the save holds a ship's place
	# in its system. Game time that passed while the scenes loaded moved the
	# station alone: the Hyperion came back inside it, blocking its bay (2026-12-20).
	var first := _galaxy()
	assert_true(first.start_new_world())
	NetworkTime._tick = 5000
	await Ticks.run(1, 5000)
	var before := _hyperion_from_io_station(first)
	assert_eq(WorldSave.save(first, store, 5001), OK)
	remove_child(first)
	first.free()
	var galaxy := _galaxy()
	galaxy.scene_loader = func(paths: PackedStringArray, done: Callable) -> void:
			NetworkTime._tick += 120  # The loading screen's frames: netfox ticks on.
			WorldBuilder.load_now(paths, done)
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	assert_eq(NetworkTime.tick, 5001, "no game time passes while it loads")
	assert_almost_eq(_hyperion_from_io_station(galaxy), before, Vector3.ONE, "as far from the station as it was")


func _hyperion_from_io_station(galaxy: Galaxy) -> Vector3:
	var station: Ship = _named(galaxy, "Io Trade Station")[0]  # Both in Sol (owner, 2026-12-22).
	return (_named(galaxy, "EASS Hyperion")[0] as Ship).global_position - station.global_position


func test_a_continued_world_keeps_the_scenario_factions_doctrine() -> void:
	_save_a_played_world()
	var galaxy := _galaxy()
	galaxy.continue_world(WorldSave.load_from(store))
	var scenario := load(Content.path_of(Galaxy.DEFAULT_SCENARIO)) as Scenario
	for f in scenario.factions:
		if f.doctrine:
			assert_not_null(galaxy.factions.find_by_name(f.name).doctrine, "%s's doctrine (not saved)" % f.name)


func test_objectives_air_groups_and_faction_members_come_from_the_save() -> void:
	# They name pilots and ships by ID, which the saved objects keep (#39).
	_save_a_played_world()
	var galaxy := _galaxy()
	galaxy.continue_world(WorldSave.load_from(store))
	var ea := galaxy.factions.find_by_name("Earth Alliance")
	assert_has(ea.member_ids, 999, "a member as saved")
	assert_eq(ea.leader_id, 77, "the leader as saved")
	assert_eq(galaxy.state.objectives.all().filter(
			func(o: Objective) -> bool: return o.description == "Saved order").size(), 1, "the saved order")


## Every object in [param galaxy]'s systems, by ship ID.
func _objects(galaxy: Galaxy) -> Dictionary:
	var out := {}
	for system in galaxy.zones.systems():
		for object in system.get_objects():
			out[object.ship_id] = object
	return out


## The first ship of [param galaxy]'s with NPC crew aboard, not a station.
func _crewed_ship(galaxy: Galaxy) -> Ship:
	for object: SpaceObject in _objects(galaxy).values():
		if object is Ship and not object.is_station and not (object as Ship).get_crew().is_empty():
			return object
	return null


func _station(galaxy: Galaxy) -> Ship:
	for object: SpaceObject in _objects(galaxy).values():
		if object is Ship and object.is_station:
			return object
	return null


func test_a_ship_flown_away_and_damaged_comes_back_where_it_was_with_its_hull_and_crew() -> void:
	var first := _galaxy()
	assert_true(first.start_new_world())
	var ship := _crewed_ship(first)
	assert_not_null(ship, "the sandbox has a crewed ship")
	ship.place(Transform3D(Basis(Vector3.UP, 1.2), Vector3(31415.9265, -27.5, 8888.125)))
	ship.linear_velocity = Vector3(0, 0, -300)
	ship.health = 17
	ship.system_healths[0].points = 1.5
	var id := ship.ship_id
	var crew := ship.get_crew().map(func(c: Character) -> Array:
			return [c.pilot_id, String(c.name), c.current_console.name if c.current_console else &""])
	var air_groups := first.state.air_groups.to_data()
	assert_eq(WorldSave.save(first, store, 5000), OK)
	remove_child(first)
	first.free()

	var galaxy := _galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	var loaded := _objects(galaxy).get(id) as Ship
	assert_not_null(loaded, "the ship is back, with its ID")
	assert_almost_eq(loaded.global_position, Vector3(31415.9265, -27.5, 8888.125), Vector3.ONE * 1e-6)
	assert_true(loaded.global_basis.orthonormalized().is_equal_approx(Basis(Vector3.UP, 1.2)), "facing as it was")
	assert_almost_eq(loaded.linear_velocity, Vector3(0, 0, -300), Vector3.ONE * 1e-6)
	assert_eq(loaded.health, 17, "its hull")
	assert_almost_eq(loaded.system_healths[0].points, 1.5, 1e-6, "its systems")
	assert_eq(loaded.get_crew().map(func(c: Character) -> Array:
			return [c.pilot_id, String(c.name), c.current_console.name if c.current_console else &""]), crew,
			"the same crew, in the same seats")
	assert_eq(galaxy.state.air_groups.to_data(), air_groups, "air groups as saved, in order")


func test_a_destroyed_station_stays_gone() -> void:
	var first := _galaxy()
	assert_true(first.start_new_world())
	var station := _station(first)
	assert_not_null(station, "the sandbox has a station")
	var id := station.ship_id
	station.destroy()
	assert_eq(WorldSave.save(first, store, 5000), OK)
	remove_child(first)
	first.free()

	var galaxy := _galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	assert_false(_objects(galaxy).has(id), "not built again from the scenario")
	assert_gt(_objects(galaxy).size(), 0, "the rest of the world is")


func test_a_lost_hull_is_not_lost_again_after_a_load() -> void:
	var first := _galaxy()
	assert_true(first.start_new_world())
	var station := _station(first)
	station.survives_zero_hull = true
	station.health = 0  # Lost: hull_lost emitted, kept at 0.
	var id := station.ship_id
	assert_eq(WorldSave.save(first, store, 5000), OK)
	remove_child(first)
	first.free()

	var galaxy := _galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	var loaded: SpaceObject = _objects(galaxy)[id]
	watch_signals(loaded)
	loaded.health = -10.0  # Hit again.
	assert_signal_not_emitted(loaded, "hull_lost", "lost once, before the save")
	assert_false(loaded.is_queued_for_deletion(), "still kept")


## Turns the save in [member store] into a format 1 one: no object tables, no
## content migrations (#38's layout).
func _make_format_1() -> void:
	var drops := []
	for table in ["objects", "object_motion", "object_hull", "object_systems", "object_rails",
			"object_jump_drive", "object_crew", "object_cargo", "migrations"]:
		drops.append(["DROP TABLE IF EXISTS " + table])
	drops.append(store.version_statement(1))
	assert_eq(store.transaction(drops), OK)


func test_a_format_1_save_is_migrated_and_still_takes_its_objects_from_the_scenario() -> void:
	var before := _save_a_played_world()
	_make_format_1()
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)
	var saved := WorldSave.load_from(store)
	assert_null(saved.objects, "format 1 kept no objects: none made up by the migration")
	var galaxy := _galaxy()
	assert_true(galaxy.continue_world(saved))
	assert_gt(_objects(galaxy).size(), 0, "objects from the scenario")
	assert_eq(galaxy.factions.size(), before.factions, "the save's records")


func test_a_save_from_a_newer_game_is_not_loaded() -> void:
	_save_a_played_world()
	store.set_version(WorldSave.FORMAT_VERSION + 1)
	assert_false(WorldSave.readable(store), "never loaded, nor overwritten by a new world")
	store.set_version(WorldSave.FORMAT_VERSION)
	assert_true(WorldSave.readable(store))


func _named(galaxy: Galaxy, ship_name: String) -> Array:
	return _objects(galaxy).values().filter(func(o: SpaceObject) -> bool: return o.name == ship_name)


func test_a_content_migration_reaches_an_older_world_once() -> void:
	_save_a_played_world()  # Saved before the migration existed.
	var migration := AddParkedStarfury.new()
	var galaxy := _galaxy()
	galaxy.content_migrations = [migration]
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	assert_eq(_named(galaxy, "Parked").size(), 1, "the new content is built")
	var id: int = _named(galaxy, "Parked")[0].ship_id
	assert_eq(WorldSave.save(galaxy, store, 6000, galaxy.saver.objects), OK)
	remove_child(galaxy)
	galaxy.free()

	var again := _galaxy()
	again.content_migrations = [migration]
	assert_true(again.continue_world(WorldSave.load_from(store)))
	assert_eq(migration.runs, 1, "run once, on the first continue")
	assert_eq(_named(again, "Parked").size(), 1, "kept, not added twice")
	assert_eq(_named(again, "Parked")[0].ship_id, id, "with the ID it was given")


func test_a_new_world_has_every_known_migration_applied() -> void:
	var migration := AddParkedStarfury.new()
	var first := _galaxy()
	first.content_migrations = [migration]
	assert_true(first.start_new_world())
	assert_eq(WorldSave.save(first, store, 5000), OK)
	remove_child(first)
	first.free()
	var saved := WorldSave.load_from(store)
	assert_eq(saved.migrations, [&"test:parked_starfury"], "its scenario already has that content")
	var galaxy := _galaxy()
	galaxy.content_migrations = [migration]
	assert_true(galaxy.continue_world(saved))
	assert_eq(migration.runs, 0)
	assert_eq(_named(galaxy, "Parked").size(), 0)


func test_an_object_whose_mod_is_gone_is_skipped_and_kept_in_the_save() -> void:
	var first := _galaxy()
	assert_true(first.start_new_world())
	var ship := _crewed_ship(first)
	var id := ship.ship_id
	var others := _objects(first).size() - 1
	assert_eq(WorldSave.save(first, store, 5000), OK)
	remove_child(first)
	first.free()
	assert_eq(store.execute("UPDATE objects SET content_id = 'gone:corvette' WHERE id = ?", [id]), OK)

	var galaxy := _galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)), "no crash, no error")
	assert_false(_objects(galaxy).has(id), "not built")
	assert_eq(_objects(galaxy).size(), others, "the rest is")
	assert_eq(WorldSave.save(galaxy, store, 6000, galaxy.saver.objects), OK)
	assert_eq(store.query("SELECT content_id FROM objects WHERE id = ?", [id]), [{"content_id": "gone:corvette"}],
			"kept for when the mod comes back")
	assert_gt(store.query("SELECT pilot_id FROM object_crew WHERE object_id = ?", [id]).size(), 0, "with its crew")


func test_an_object_a_migration_adds_but_cannot_build_is_still_saved() -> void:
	_save_a_played_world()
	var migration := AddParkedStarfury.new()
	migration.content_id = &"gone:corvette"  # Its mod isn't loaded on this server.
	var galaxy := _galaxy()
	galaxy.content_migrations = [migration]
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	assert_eq(_named(galaxy, "Parked").size(), 0, "not built")
	assert_eq(WorldSave.save(galaxy, store, 6000, galaxy.saver.objects), OK)
	assert_eq(store.query("SELECT content_id FROM objects WHERE name = 'Parked'"), [{"content_id": "gone:corvette"}],
			"saved with the migration's name: built once its mod is back, never lost")


## name -> turn of everything on rails in [param galaxy].
func _turns(galaxy: Galaxy) -> Dictionary:
	var out := {}
	for system in galaxy.zones.systems():
		for o: SpaceObject in system.get_objects():
			var rails := o.get_component(OrbitRails) as OrbitRails
			if rails and rails.is_active():
				out[String(o.name)] = o.global_basis.get_rotation_quaternion()
	return out


## A sandbox saved with its gate turned [param by] radians since; the turns it had.
func _save_turned(by := 0.0) -> Dictionary:
	var first := _galaxy()
	assert_true(first.start_new_world())
	if by:
		var gate: SpaceObject = first.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5 Jump Gate")
		(gate.get_component(OrbitRails) as OrbitRails)._basis = Basis(Vector3.UP, by)
		await Ticks.run(1, 0)
	var turns := _turns(first)
	assert_eq(WorldSave.save(first, store, 1), OK)
	remove_child(first)
	first.free()
	return turns


func _assert_turns(want: Dictionary) -> void:
	var galaxy := _galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	var got := _turns(galaxy)
	assert_gt(want.size(), 2, "stations and gates")
	for n: String in want:
		assert_lt((got[n] as Quaternion).angle_to(want[n]), 0.001, "%s faces the way it did" % n)


func test_stations_and_gates_on_rails_keep_their_turn() -> void:
	_assert_turns(await _save_turned(1.0))


func test_a_save_from_before_turns_were_kept_takes_them_from_its_scenario() -> void:
	var want := await _save_turned()
	var undo := []
	for column in ["qx", "qy", "qz", "qw"]:
		undo.append(["ALTER TABLE object_rails DROP COLUMN " + column])
	undo.append(store.version_statement(6))
	assert_eq(store.transaction(undo), OK)
	assert_eq(WorldSave.migrate(store), OK)
	_assert_turns(want)
