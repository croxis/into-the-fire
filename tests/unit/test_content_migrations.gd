extends GutTest
## Saves slice 5 (#40): named content migrations, Factorio style. Content a
## scenario gains after a world started reaches its save through a migration
## that runs once, on the save's records, and respects what players changed.


## Adds a trade station near Europa unless the world already has a station
## there (as a scenario update would).
class AddEuropaStation:
	extends ContentMigration

	const SPOT := Vector3(1000, 0, -2000)
	var runs := 0

	func _init() -> void:
		id = &"test:europa_station"

	func migrate(world: WorldSave.Saved) -> void:
		runs += 1
		if has_station_near(world, &"test:sol", SPOT, 5000.0):
			return
		var station := ObjectRecord.new()
		station.object_id = world.ids.next_ship()
		station.kind = &"ship"
		station.content_id = &"test:trade_station"
		station.system = &"test:sol"
		station.is_station = true
		station.motion = ObjectRecord.Motion.new()
		station.motion.position = SPOT
		add_object(world, station)


class OtherScenarioOnly:
	extends ContentMigration

	var runs := 0

	func _init() -> void:
		id = &"test:other_scenario"
		scenarios = [&"test:pvp"]

	func migrate(_world: WorldSave.Saved) -> void:
		runs += 1


## A saved world in scenario test:sandbox with one ship (ID 1) in test:sol.
func _saved(objects := true) -> WorldSave.Saved:
	var saved := WorldSave.Saved.new()
	saved.scenario_id = &"test:sandbox"
	saved.ids = WorldIds.new()
	if objects:
		saved.objects = ObjectSave.new()
		var ship := ObjectRecord.new()
		ship.object_id = saved.ids.next_ship()
		ship.content_id = &"test:fighter"
		ship.system = &"test:sol"
		saved.objects.records.append(ship)
	return saved


func _stations(saved: WorldSave.Saved) -> Array:
	return saved.objects.records.filter(func(r: ObjectRecord) -> bool: return r.is_station)


func test_a_migration_runs_once() -> void:
	var saved := _saved()
	var migration := AddEuropaStation.new()
	assert_eq(ContentMigrations.run(saved, [migration]), [&"test:europa_station"], "names what ran")
	assert_eq(_stations(saved).size(), 1, "the station is added")
	assert_eq(_stations(saved)[0].object_id, 2, "with a new ID from the world's counter")
	assert_eq(saved.migrations, [&"test:europa_station"], "recorded as applied")
	assert_eq(ContentMigrations.run(saved, [migration]), [], "applied already")
	assert_eq(migration.runs, 1)
	assert_eq(_stations(saved).size(), 1)


func test_a_migration_leaves_a_spot_players_changed() -> void:
	var saved := _saved()
	var built := ObjectRecord.new()  # Players built their own station there.
	built.object_id = saved.ids.next_ship()
	built.content_id = &"test:outpost"
	built.system = &"test:sol"
	built.is_station = true
	built.motion = ObjectRecord.Motion.new()
	built.motion.position = AddEuropaStation.SPOT + Vector3(3000, 0, 0)
	saved.objects.records.append(built)
	assert_eq(ContentMigrations.run(saved, [AddEuropaStation.new()]), [&"test:europa_station"])
	assert_eq(_stations(saved), [built], "no second station")
	assert_eq(saved.migrations, [&"test:europa_station"], "applied all the same: never asks again")


func test_a_migration_for_another_scenario_is_marked_without_running() -> void:
	var saved := _saved()
	var other := OtherScenarioOnly.new()
	assert_eq(ContentMigrations.run(saved, [other]), [])
	assert_eq(other.runs, 0)
	assert_eq(saved.migrations, [&"test:other_scenario"])


func test_a_save_without_objects_marks_every_migration_without_running() -> void:
	var saved := _saved(false)  # Format 1: objects from the scenario as it is now.
	var migration := AddEuropaStation.new()
	assert_eq(ContentMigrations.run(saved, [migration]), [])
	assert_eq(migration.runs, 0)
	assert_eq(saved.migrations, [&"test:europa_station"])


func test_migrations_run_in_the_order_given_after_those_applied() -> void:
	var saved := _saved()
	saved.migrations.assign([&"test:other_scenario"])
	var first := AddEuropaStation.new()
	var second := OtherScenarioOnly.new()
	second.id = &"test:all_scenarios"
	second.scenarios.clear()
	assert_eq(ContentMigrations.run(saved, [second, OtherScenarioOnly.new(), first]),
			[&"test:all_scenarios", &"test:europa_station"])
	assert_eq(saved.migrations, [&"test:other_scenario", &"test:all_scenarios", &"test:europa_station"])


func test_a_name_no_mod_knows_stays_applied() -> void:
	var saved := _saved()
	saved.migrations.assign([&"gone:old_fix"])
	ContentMigrations.run(saved, [AddEuropaStation.new()])
	assert_eq(saved.migrations, [&"gone:old_fix", &"test:europa_station"], "kept: never run again if its mod returns")


func test_the_registry_gives_migrations_in_manifest_order() -> void:
	var registry := ContentRegistry.new()
	var path := "res://tests/unit/noop_migration.gd"
	registry.register(&"zz:first", &"migration", path)
	registry.register(&"aa:second", &"migration", path)
	registry.register(&"aa:ship", &"ship", "res://x.tscn")
	assert_eq(ContentMigrations.names(ContentMigrations.known(registry)), [&"zz:first", &"aa:second"],
			"registration order (mod load order, then manifest order), not sorted")
