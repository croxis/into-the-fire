extends GutTest
## The Sandbox's Hyperion guards Io Trade Station, so its helmsman must hold it there
## (HoldStation), wherever it was left (owner, 2026-12-30), and take it back to its post
## (ShipPost) when ordered to. The
## station rides at a fixed offset from the gate, which no free ship's orbit follows: started
## with exactly its velocity, a coasting ship was 78 km away after 81 minutes (2026-12-30).

const Ticks := preload("res://tests/unit/ticks.gd")
const MINUTES := 5

var galaxy: Galaxy
var sol: System
var hyperion: Ship
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.start_new_world()  # The Sandbox, the default.
	sol = galaxy.zones.system_for_content(&"b5:sol_system")
	for ship in sol.get_ships():
		if ship.name == "EASS Hyperion":
			hyperion = ship
	# Systems without a player in longer steps, as on a server: minutes are quick to run.
	for stepper: ZoneStepper in get_tree().get_nodes_in_group(ZoneStepper.GROUP):
		stepper.quiet_ticks = 4


func after_each() -> void:
	NetworkTime._tick = _saved_tick


## Where it is from the station at [param tick]. Not its distance: it drifts past at first,
## and is 5 km away again after 15 minutes.
func _from_station(tick: int) -> Vector3:
	return hyperion.global_position - sol.ephemeris.position_of(&"io_station", System.seconds_at(tick))


func test_the_hyperion_stays_by_ios_station() -> void:
	var start := _from_station(0)
	assert_almost_eq(start.length(), 5000.0, 1.0)
	var ticks := MINUTES * 3600
	await Ticks.run(ticks, 0, 4)
	var moved := _from_station(ticks).distance_to(start)
	gut.p("moved %.1f m from its place in %d minutes" % [moved, MINUTES])
	assert_lt(moved, 50.0, "it holds its place beside the station")


func _helmsman() -> Character:
	return (hyperion.get_node("Consoles/Helm") as Console).occupant


## Puts it [param offset] from the station, still beside it.
func _leave_it_at(offset: Vector3) -> void:
	var station := sol.ephemeris.position_of(&"io_station", System.seconds_at(0))
	_helmsman().ai_pilot.stop()
	hyperion.place(Transform3D(hyperion.global_basis, station + offset))
	hyperion.linear_velocity = sol.ephemeris.velocity_of(&"io_station", System.seconds_at(0))


func test_moved_elsewhere_it_holds_there_not_at_its_post() -> void:
	_leave_it_at(Vector3(5000, 2000, 0))
	await Ticks.run(3600, 0, 4)
	assert_lt(_from_station(3600).distance_to(Vector3(5000, 2000, 0)), 50.0)


func test_ordered_back_to_its_post_it_goes_there_and_holds() -> void:
	assert_eq([hyperion.post.system, hyperion.post.body_id, hyperion.post.offset],
			[&"b5:sol_system", &"io_station", Vector3(5000, 0, 0)], "its post, from the scenario")
	_leave_it_at(Vector3(5000, 2000, 0))
	var board := galaxy.state.objectives
	var order := board.assign(Objective.Type.RETURN_TO_POST, 0, _helmsman().pilot_id, hyperion.faction_id,
			{"anchor_ship_id": hyperion.ship_id}, "Back to your post")
	var tick := 0
	while not order.is_closed() and tick < 10 * 3600:
		await Ticks.run(600, tick, 4)
		tick += 600
	gut.p("there after %d s" % (tick / 60))
	assert_eq(order.state, Objective.State.COMPLETED)
	await Ticks.run(3600, tick, 4)
	var off := _from_station(tick + 3600).distance_to(hyperion.post.offset)
	gut.p("%.1f m from its post a minute later" % off)
	assert_lt(off, 150.0, "and holds there")


func test_cleared_to_dock_it_lets_go_and_glides_in() -> void:
	await Ticks.run(120, 0)  # Pilots think after a second of frames.
	assert_true(_helmsman().ai_pilot.station().is_finite(), "it holds here first")
	var io: Ship
	for ship in sol.get_ships():
		if ship.name == "Io Trade Station":
			io = ship
	for ship in sol.get_ships():
		if ship.is_docked():
			ship.leave()  # The Tradewind: the dock is free.
	await Ticks.run(10, 120)
	io.deck.request_dock(hyperion)
	assert_not_null(io.deck.cleared_lane(hyperion), "cleared")
	await Ticks.run(30, 130)
	assert_false(_helmsman().ai_pilot.has_orders(), "hands off")


func test_its_post_is_in_the_ships_record() -> void:
	var record := hyperion.to_record()
	assert_eq(record.post.offset, Vector3(5000, 0, 0))
	record.post.offset.x = 1.0
	assert_eq(hyperion.post.offset.x, 5000.0, "a record's is its own copy")


func test_a_world_from_before_posts_gets_the_hyperions_and_keeps_it() -> void:
	hyperion.post = null
	galaxy.state.migrations.erase(&"b5:post_hyperion")
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, 0), OK)
	assert_eq(store.transaction([["DROP TABLE object_post"], store.version_statement(21)]), OK)
	assert_eq(WorldSave.migrate(store), OK)
	for boot in 2:  # By the content migration, then from the save.
		var again: Galaxy = preload("res://Galaxy.tscn").instantiate()
		add_child_autofree(again)
		assert_true(again.continue_world(WorldSave.load_from(store)))
		var back: Ship
		for ship in again.zones.system_for_content(&"b5:sol_system").get_ships():
			if ship.name == "EASS Hyperion":
				back = ship
		assert_not_null(back.post)
		if back.post:
			assert_eq([back.post.system, back.post.body_id, back.post.offset],
					[&"b5:sol_system", &"io_station", Vector3(5000, 0, 0)])
		assert_eq(WorldSave.save(again, store, 0), OK)
	store.close()
