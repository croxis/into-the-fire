extends GutTest
## Saves slice 4 (#39): a world's objects (ObjectRecord) in their tables, one
## per component, and back. Records here are written by hand, so nothing
## expected comes from the code under test. In-memory databases only.

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)


func after_each() -> void:
	store.close()


## A damaged Starfury flown away from its start, with a crew of two.
func _starfury() -> ObjectRecord:
	var r := ObjectRecord.new()
	r.object_id = 7
	r.kind = &"ship"
	r.content_id = &"b5:aurora_starfury"
	r.name = "Alpha 1"
	r.system = &"b5:sol"
	r.faction_id = 3
	r.survives_zero_hull = true
	r.hull_lost = true
	r.motion = ObjectRecord.Motion.new()
	r.motion.position = Vector3(123456789.125, -0.5, 1e-3)
	r.motion.basis = Basis(Vector3(1, 2, 3).normalized(), 0.7)
	r.motion.linear_velocity = Vector3(0, 0, -250.25)
	r.motion.angular_velocity = Vector3(0, 0.5, 0)
	r.health = ObjectRecord.Hull.new()
	r.health.hull = 42
	r.health.system_points = PackedFloat32Array([3.5, 0.0, 10.0])
	r.jump_drive = ObjectRecord.Drive.new()
	r.jump_drive.target = TimedEffect.Target.OPEN
	r.jump_drive.since_tick = 9000
	r.jump_drive.direction = 1
	r.crew.assign([_crew(11, "Keffer", ^"Consoles/Cockpit"), _crew(12, "Passenger", NodePath())])
	r.crew[0].wing = "Alpha"
	r.crew[0].wing_carrier_id = 99
	r.crew[1].on_duty = false
	r.crew[0].wing_commander = true
	r.crew[1].rank = 2
	return r


func _crew(pilot_id: int, crew_name: String, seat: NodePath) -> ObjectRecord.Crew:
	var c := ObjectRecord.Crew.new()
	c.pilot_id = pilot_id
	c.name = crew_name
	c.faction_id = 3
	c.seat = seat
	return c


## Babylon 5 on rails round a body: no motion of its own.
func _station() -> ObjectRecord:
	var r := ObjectRecord.new()
	r.object_id = 1
	r.kind = &"ship"
	r.content_id = &"b5:babylon_5"
	r.system = &"b5:ran"
	r.faction_id = 2
	r.is_station = true
	r.rails = ObjectRecord.Rails.new()
	r.rails.body_id = &"b5:epsilon_3"
	r.rails.offset = Vector3(0, 0, 50000.5)
	r.rails.turn = Quaternion(Vector3.UP, 2.5)
	r.health = ObjectRecord.Hull.new()
	r.health.hull = 1000000
	return r


func _save(objects: ObjectSave, records: Array[ObjectRecord]) -> void:
	assert_eq(store.transaction(objects.statements(records)), OK)


func _by_id(records: Array[ObjectRecord]) -> Dictionary:
	var out := {}
	for r in records:
		out[r.object_id] = r
	return out


func test_objects_come_back_from_the_save_with_every_component() -> void:
	_save(ObjectSave.new(), [_station(), _starfury()])

	var loaded := ObjectSave.load_from(store)
	assert_not_null(loaded, "the save holds objects")
	var got := _by_id(loaded.records)
	assert_eq(got.size(), 2)
	var ship: ObjectRecord = got[7]
	var want := _starfury()
	for field in ["object_id", "kind", "content_id", "name", "system", "faction_id", "invulnerable",
			"survives_zero_hull", "hull_lost", "excluded_from_picture"]:
		assert_eq(ship.get(field), want.get(field), field)
	assert_eq(ship.motion.position, want.motion.position, "position, to the last bit")
	assert_true(ship.motion.basis.is_equal_approx(want.motion.basis), "turn")
	assert_eq(ship.motion.linear_velocity, want.motion.linear_velocity)
	assert_eq(ship.motion.angular_velocity, want.motion.angular_velocity)
	assert_eq(ship.health.hull, 42)
	assert_eq(ship.health.system_points, want.health.system_points)
	assert_null(ship.rails)
	assert_eq(ship.jump_drive.target, TimedEffect.Target.OPEN)
	assert_eq(ship.jump_drive.since_tick, 9000)
	assert_eq(ship.jump_drive.direction, 1)
	assert_eq(ship.crew.size(), 2, "crew in order")
	for i in 2:
		for field in ["pilot_id", "name", "faction_id", "rank", "on_duty", "wing", "wing_carrier_id", "seat",
				"wing_commander"]:
			assert_eq(ship.crew[i].get(field), want.crew[i].get(field), "crew %d %s" % [i, field])
	var station: ObjectRecord = got[1]
	assert_null(station.motion, "on rails: the rails place it")
	assert_eq(station.rails.body_id, &"b5:epsilon_3")
	assert_eq(station.rails.offset, Vector3(0, 0, 50000.5))
	assert_eq(station.rails.turn, Quaternion(Vector3.UP, 2.5), "it keeps its turn, which the rails do not set")
	assert_null(station.jump_drive, "no drive: its scene's defaults")
	assert_eq(station.crew.size(), 0)


func test_a_save_missing_a_component_table_loads_that_component_as_defaults() -> void:
	_save(ObjectSave.new(), [_starfury()])
	assert_eq(store.execute("DROP TABLE object_jump_drive"), OK)  # As a save made before drives were.
	assert_eq(store.execute("DROP TABLE object_systems"), OK)

	var ship: ObjectRecord = ObjectSave.load_from(store).records[0]
	assert_null(ship.jump_drive, "no table: its scene's drive")
	assert_eq(ship.health.hull, 42, "the other components still load")
	assert_eq(ship.health.system_points.size(), 0, "no table: its scene's systems")
	assert_eq(ship.crew.size(), 2)


func test_cargo_comes_back_and_only_a_changed_hold_is_written() -> void:
	var ship := _starfury()
	ship.cargo = ObjectRecord.Cargo.new()
	ship.cargo.units = {&"b5:water": 12, &"b5:foodstuffs": 0}
	_save(ObjectSave.new(), [_station(), ship])
	var loaded := ObjectSave.load_from(store)
	var got := _by_id(loaded.records)
	assert_eq(got[7].cargo.units, ship.cargo.units, "a good it has none of too")
	assert_null(got[1].cargo, "no rows: not known")
	_save(loaded, [got[1], got[7]])  # A load's first save may write its motion again.
	assert_eq(_writes(loaded, [got[1], got[7]]).size(), 0, "nothing changed, nothing written")
	got[7].cargo.units[&"b5:water"] = 11
	var writes := _writes(loaded, [got[1], got[7]])
	assert_true(writes.all(func(w: Array) -> bool: return "object_cargo" in String(w[0])), "its hold only")
	assert_eq(writes.size(), 3, "out, and both rows in")


func test_a_save_from_before_objects_were_kept_holds_none() -> void:
	assert_null(ObjectSave.load_from(store), "no objects table: its objects come from its scenario")


func test_a_destroyed_station_stays_destroyed_and_a_destroyed_ship_is_dropped() -> void:
	var objects := ObjectSave.new()
	_save(objects, [_station(), _starfury()])
	_save(objects, [])  # Both destroyed.

	assert_eq(ObjectSave.load_from(store).records.size(), 0, "neither comes back")
	var rows := store.query("SELECT id, destroyed FROM objects")
	assert_eq(rows.size(), 1, "only the station is kept")
	assert_eq(int(rows[0].id), 1)
	assert_eq(int(rows[0].destroyed), 1, "as destroyed")
	assert_eq(store.query("SELECT * FROM object_hull").size(), 0, "with no component rows")
	assert_eq(store.query("SELECT * FROM object_crew").size(), 0, "the ship's crew gone with it")


func test_a_station_loaded_then_destroyed_stays_destroyed() -> void:
	_save(ObjectSave.new(), [_station()])
	var loaded := ObjectSave.load_from(store)
	# Built again from its records; whether it's a station comes from its scene.
	var babylon_5: Ship = autofree(Ship.new())
	babylon_5.ship_id = 1
	babylon_5.is_station = true
	loaded.note_built([babylon_5])
	_save(loaded, [])

	assert_eq(store.query("SELECT id FROM objects WHERE destroyed = 1").size(), 1)


## The statements of [param objects]' next save that write rows (the schema,
## made once, aside).
func _writes(objects: ObjectSave, records: Array[ObjectRecord]) -> Array:
	return objects.statements(records).filter(
			func(s: Array) -> bool: return not String(s[0]).begins_with("CREATE"))


func test_a_save_with_nothing_changed_writes_no_object_rows() -> void:
	var objects := ObjectSave.new()
	_save(objects, [_station(), _starfury()])
	assert_eq(_writes(objects, [_station(), _starfury()]), [])


func test_a_save_after_a_load_writes_only_what_changed_since() -> void:
	_save(ObjectSave.new(), [_station(), _starfury()])
	var loaded := ObjectSave.load_from(store)
	var hit := _starfury()
	hit.health.hull = 30

	var writes := _writes(loaded, [_station(), hit])
	assert_eq(writes.size(), 2, "its hull row replaced, nothing else: %s" % [writes])
	assert_true(String(writes[0][0]).begins_with("DELETE FROM object_hull"))
	assert_true(String(writes[1][0]).begins_with("INSERT INTO object_hull"))
	assert_eq(store.transaction(writes), OK)
	assert_eq(_by_id(ObjectSave.load_from(store).records)[7].health.hull, 30, "written")


func test_a_pilot_who_moves_to_another_ship_is_saved_aboard_it() -> void:
	var objects := ObjectSave.new()
	var carrier := _station()
	carrier.object_id = 99
	var fighter := _starfury()
	_save(objects, [carrier, fighter])
	# Docked: the fighter is gone, its pilot aboard the carrier.
	carrier.crew.assign([fighter.crew[0]])
	_save(objects, [carrier])

	var crew: Array[ObjectRecord.Crew] = _by_id(ObjectSave.load_from(store).records)[99].crew
	assert_eq(crew.size(), 1)
	assert_eq(crew[0].pilot_id, 11)


func test_after_a_failed_write_the_next_save_rewrites_every_object() -> void:
	var objects := ObjectSave.new()
	_save(objects, [_station(), _starfury()])
	var lost := objects.statements([_station()])  # Never written (it failed)...
	assert_gt(lost.size(), 0)
	objects.forget()  # ...as WorldSaver finds out.

	_save(objects, [_station()])
	var got := _by_id(ObjectSave.load_from(store).records)
	assert_eq(got.keys(), [1], "the ship destroyed meanwhile is gone")
	assert_eq(store.query("SELECT * FROM object_crew").size(), 0)


func test_an_object_that_could_not_be_built_again_is_left_in_the_save() -> void:
	_save(ObjectSave.new(), [_station(), _starfury()])
	var loaded := ObjectSave.load_from(store)
	# Its mod was removed: only the station was built.
	var babylon_5: Ship = autofree(Ship.new())
	babylon_5.ship_id = 1
	babylon_5.is_station = true
	loaded.note_built([babylon_5])
	_save(loaded, [_station()])
	assert_true(_by_id(ObjectSave.load_from(store).records).has(7), "kept for a boot that has its mod")

	loaded.forget()  # Even through a full rewrite.
	_save(loaded, [_station()])
	var ship: ObjectRecord = _by_id(ObjectSave.load_from(store).records).get(7)
	assert_not_null(ship)
	assert_eq(ship.crew.size(), 2 if ship else -1, "with its crew")


func test_a_station_destroyed_before_a_failed_write_still_stays_destroyed() -> void:
	var objects := ObjectSave.new()
	_save(objects, [_station(), _starfury()])
	objects.statements([_starfury()])  # The station destroyed; this write failed.
	objects.forget()
	_save(objects, [_starfury()])
	assert_eq(store.query("SELECT id FROM objects WHERE destroyed = 1").size(), 1)


func test_a_new_world_saved_over_an_old_one_replaces_its_tombstones() -> void:
	var old := ObjectSave.new()
	_save(old, [_station()])
	_save(old, [])  # A tombstone with ID 1.
	_save(ObjectSave.new(), [_station()])  # A new world: its IDs start from 1 again.
	assert_eq(ObjectSave.load_from(store).records.size(), 1, "the new world's station")


func test_systems_without_a_hull_row_keep_the_scenes_hull() -> void:
	_save(ObjectSave.new(), [_starfury()])
	assert_eq(store.execute("DROP TABLE object_hull"), OK)
	var ship: ObjectRecord = ObjectSave.load_from(store).records[0]
	assert_eq(ship.health.system_points, _starfury().health.system_points)
	assert_lt(ship.health.hull, 0, "no hull: WorldSpawner keeps its scene's")


func test_a_tombstone_in_the_save_survives_a_full_rewrite_after_a_load() -> void:
	var objects := ObjectSave.new()
	_save(objects, [_station(), _starfury()])
	_save(objects, [_starfury()])  # The station destroyed.
	var loaded := ObjectSave.load_from(store)
	loaded.forget()
	_save(loaded, [_starfury()])
	assert_eq(store.query("SELECT id FROM objects WHERE destroyed = 1").size(), 1)
