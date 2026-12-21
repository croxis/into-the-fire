extends GutTest
## Saves slice 6 (#41): the player journal's rows, one per player character,
## through an in-memory database. Entries are written by hand, so nothing
## expected comes from the code under test.

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)


func after_each() -> void:
	store.close()


## Ivanova in a Starfury she launched from Babylon 5, at tick 9000.
func _ivanova() -> PlayerJournal.Entry:
	var e := PlayerJournal.Entry.new()
	e.player_id = 3
	e.pilot_id = 41
	e.name = "Ivanova"
	e.faction_id = 2
	e.rank = 4
	e.wing = "Alpha"
	e.wing_carrier_id = 10
	e.ship_id = 77
	e.seat = ^"Consoles/Cockpit"
	e.home_id = 10
	e.left_ship_id = 0
	e.system = &"b5:ran"
	e.motion = ObjectRecord.Motion.new()
	e.motion.position = Vector3(123456789.125, -0.5, 1e-3)
	e.motion.basis = Basis(Vector3(1, 2, 3).normalized(), 0.7)
	e.motion.linear_velocity = Vector3(0, 0, -250.25)
	e.motion.angular_velocity = Vector3(0, 0.5, 0)
	e.tick = 9000
	e.event = &"launch"
	return e


func _write(statements: Array) -> void:
	assert_eq(store.transaction([[PlayerJournal.TABLE]] + statements), OK)


func test_an_entry_comes_back_as_written() -> void:
	_write([PlayerJournal.upsert(_ivanova())])
	var entries := PlayerJournal.load_from(store)
	assert_eq(entries.size(), 1)
	var e: PlayerJournal.Entry = entries[0]
	assert_eq([e.player_id, e.pilot_id, e.name, e.faction_id, e.rank, e.wing, e.wing_carrier_id],
			[3, 41, "Ivanova", 2, 4, "Alpha", 10])
	assert_eq([e.ship_id, e.seat, e.home_id, e.left_ship_id, e.system, e.tick, e.event],
			[77, ^"Consoles/Cockpit", 10, 0, &"b5:ran", 9000, &"launch"])
	assert_eq(e.motion.position, Vector3(123456789.125, -0.5, 1e-3), "doubles kept whole")
	assert_true(e.motion.basis.is_equal_approx(Basis(Vector3(1, 2, 3).normalized(), 0.7)))
	assert_eq(e.motion.linear_velocity, Vector3(0, 0, -250.25))
	assert_eq(e.motion.angular_velocity, Vector3(0, 0.5, 0))


func test_a_later_event_replaces_the_players_row() -> void:
	_write([PlayerJournal.upsert(_ivanova())])
	var docked := _ivanova()
	docked.ship_id = 10
	docked.seat = NodePath()
	docked.left_ship_id = 77
	docked.motion = null  # Babylon 5 is on rails: no motion of its own.
	docked.tick = 9600
	docked.event = &"dock"
	_write([PlayerJournal.upsert(docked)])
	var entries := PlayerJournal.load_from(store)
	assert_eq(entries.size(), 1, "one row per player")
	var e: PlayerJournal.Entry = entries[0]
	assert_eq([e.ship_id, e.seat, e.left_ship_id, e.tick, e.event], [10, NodePath(), 77, 9600, &"dock"])
	assert_null(e.motion)


func test_a_death_removes_the_row() -> void:
	var other := _ivanova()
	other.player_id = 5
	other.name = "Sheridan"
	_write([PlayerJournal.upsert(_ivanova()), PlayerJournal.upsert(other)])
	_write([PlayerJournal.delete(3)])
	var names := PlayerJournal.load_from(store).map(func(e: PlayerJournal.Entry) -> String: return e.name)
	assert_eq(names, ["Sheridan"])


func test_a_save_without_the_table_has_no_entries() -> void:
	assert_eq(store.transaction([store.version_statement(3)]), OK)
	assert_eq(PlayerJournal.load_from(store), [])


func test_format_step_4_makes_the_journal_table() -> void:
	assert_eq(store.transaction([[WorldSave.MIGRATIONS_TABLE], store.version_statement(3)]), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)
	assert_true(store.has_table("player_characters"))
	assert_eq(PlayerJournal.load_from(store), [])
