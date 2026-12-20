extends GutTest
## Saves slice 6 (#41): a world killed mid-session (no shutdown save) comes back
## with each player character where the journal says. Events go through the
## game's own code (spawn, launch, jump, dock, death) after the last save, then
## the world is freed without saving (the crash) and continued from the database.

const PLAYER_ID := 3

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	NetworkTime._tick = 0


func after_each() -> void:
	store.close()
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _galaxy() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	return galaxy


## A new sandbox world saved in the test's store.
func _world() -> Galaxy:
	var galaxy := _galaxy()
	assert_true(galaxy.start_new_world())
	galaxy.saver.store = store
	return galaxy


## The sandbox's Hyperion, a carrier in Ran.
func _hyperion(galaxy: Galaxy) -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if Content.registry.id_of(ship.scene_file_path) == &"b5:hyperion":
				return ship
	return null


## Ivanova enters the world aboard the Hyperion, as a player's first spawn does.
func _spawn_ivanova(galaxy: Galaxy) -> Character:
	var hyperion := _hyperion(galaxy)
	var faction := galaxy.factions.get_by_id(hyperion.faction_id)
	var ivanova := galaxy.spawns.enter_world(hyperion, "Ivanova", faction, 0, PLAYER_ID)
	assert_not_null(ivanova)
	return ivanova


## Ivanova launches from the Hyperion; her fighter.
func _launch(galaxy: Galaxy) -> Ship:
	var ivanova := galaxy.zones.player_character(PLAYER_ID)
	assert_eq(ShipLaunch.launch(_hyperion(galaxy), ivanova, galaxy.ids), "")
	return galaxy.zones.player_character(PLAYER_ID).current_ship


func _save_at(galaxy: Galaxy, tick: int) -> void:
	NetworkTime._tick = tick
	assert_eq(galaxy.saver.save_now(), OK)


## The process dies: the journal's queued writes are on disk (the writer
## thread runs on), but there is no shutdown save.
func _crash(galaxy: Galaxy) -> void:
	assert_eq(store.flush(), OK)
	galaxy.saver.store = null
	remove_child(galaxy)
	galaxy.free()


func _continue() -> Galaxy:
	var galaxy := _galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	return galaxy


func _ship(galaxy: Galaxy, ship_id: int) -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.ship_id == ship_id:
				return ship
	return null


func test_a_player_saved_aboard_comes_back_aboard_and_away() -> void:
	var world := _world()
	var before := _spawn_ivanova(world)
	var pilot_id := before.pilot_id
	var hyperion_id := _hyperion(world).ship_id
	_save_at(world, 1000)
	_crash(world)
	var galaxy := _continue()
	var ivanova := galaxy.zones.player_character(PLAYER_ID)
	assert_not_null(ivanova, "her character came back")
	assert_eq(String(ivanova.name), "Ivanova")
	assert_eq(ivanova.pilot_id, pilot_id, "the same pilot")
	assert_eq(ivanova.current_ship.ship_id, hyperion_id, "aboard the Hyperion")
	assert_false(ivanova.player_connected, "her player is not connected yet")
	assert_false(ivanova.on_duty, "off duty until she logs in")


func test_a_spawn_after_the_save_is_kept() -> void:
	var world := _world()
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	_spawn_ivanova(world)
	var hyperion_id := _hyperion(world).ship_id
	_crash(world)
	var ivanova := _continue().zones.player_character(PLAYER_ID)
	assert_not_null(ivanova, "the journal kept her spawn")
	assert_eq(ivanova.current_ship.ship_id, hyperion_id)


func test_a_fighter_launched_after_the_save_puts_its_pilot_back_aboard_its_carrier() -> void:
	var world := _world()
	_spawn_ivanova(world)
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	var fighter_id := _launch(world).ship_id
	var hyperion_id := _hyperion(world).ship_id
	_crash(world)
	var galaxy := _continue()
	var ivanova := galaxy.zones.player_character(PLAYER_ID)
	assert_eq(ivanova.current_ship.ship_id, hyperion_id, "back aboard the carrier she left (owner)")
	assert_null(_ship(galaxy, fighter_id), "her fighter, never saved, is not rebuilt")


func test_a_jump_after_the_save_moves_her_ship() -> void:
	var world := _world()
	_spawn_ivanova(world)
	var fighter := _launch(world)
	var fighter_id := fighter.ship_id
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	ZoneTransfer.move(fighter, world.zones.hyperspace(), Transform3D(Basis(), Vector3(5000, 0, 0)),
			Vector3(0, 0, -300), Vector3.ZERO)
	_crash(world)
	var galaxy := _continue()
	var ivanova := galaxy.zones.player_character(PLAYER_ID)
	assert_eq(ivanova.current_ship.ship_id, fighter_id, "in her fighter")
	assert_eq(System.find_for(ivanova.current_ship), galaxy.zones.hyperspace(), "in hyperspace")
	assert_almost_eq(ivanova.current_ship.global_position, Vector3(5000, 0, 0), Vector3.ONE * 0.01,
			"where she came out")
	assert_eq(ivanova.current_console, ivanova.current_ship.get_node("Consoles/Cockpit"), "at its controls")


func test_a_dock_after_the_save_leaves_no_empty_fighter() -> void:
	var world := _world()
	_spawn_ivanova(world)
	var fighter := _launch(world)
	var fighter_id := fighter.ship_id
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	fighter.is_spawning = false  # Clear of the bay, as ShipLaunch's timer makes it.
	assert_eq(DockingPolicy.try_dock(_hyperion(world), fighter), "")
	var hyperion_id := _hyperion(world).ship_id
	_crash(world)
	var galaxy := _continue()
	assert_eq(galaxy.zones.player_character(PLAYER_ID).current_ship.ship_id, hyperion_id, "aboard")
	assert_null(_ship(galaxy, fighter_id), "the fighter she docked is gone, though the save held it")


func test_a_death_after_the_save_leaves_no_character() -> void:
	var world := _world()
	_spawn_ivanova(world)
	var fighter := _launch(world)
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	world.spawns.rules.mode = RespawnRules.Mode.NONE
	world.spawns.on_ship_destroyed(fighter)
	fighter.queue_free()
	_crash(world)
	assert_null(_continue().zones.player_character(PLAYER_ID), "she died: she picks a spawn")


func test_ids_handed_out_after_the_save_are_not_handed_out_again() -> void:
	var world := _world()
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	var pilot_id := _spawn_ivanova(world).pilot_id
	var fighter_id := _launch(world).ship_id
	_crash(world)
	var galaxy := _continue()
	assert_gt(galaxy.ids.next_pilot(), pilot_id, "her pilot ID stays hers")
	assert_gt(galaxy.ids.next_ship(), fighter_id, "nor is her fighter's ID handed out again")


func test_an_event_in_the_saves_own_tick_is_kept() -> void:
	# Ticks span frames: a launch in a later frame of the save's tick is written after the save.
	var world := _world()
	_spawn_ivanova(world)
	_save_at(world, 1000)
	var fighter_id := _launch(world).ship_id
	var hyperion_id := _hyperion(world).ship_id
	_crash(world)
	var galaxy := _continue()
	var ivanova := galaxy.zones.player_character(PLAYER_ID)
	assert_not_null(ivanova, "not lost with a fighter the save never held")
	assert_eq(ivanova.current_ship.ship_id, hyperion_id)
	assert_null(_ship(galaxy, fighter_id))
