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


## The sandbox's Hyperion, a carrier by Io Station in Sol.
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


func test_a_dock_into_a_carrier_the_save_lacks_keeps_the_fighter() -> void:
	# A Raider carrier that arrived since the save (#60) is not rebuilt, so a
	# fighter kept in its hangar would be in no ship at all.
	var world := _world()
	var raiders := world.factions.find_by_name("Raiders")
	var carrier := _raider_carriers(world)[0] as Ship
	world.spawns.enter_world(carrier, "Ivanova", raiders, 0, PLAYER_ID)
	assert_eq(ShipLaunch.launch(carrier, world.zones.player_character(PLAYER_ID), world.ids), "")
	var fighter := world.zones.player_character(PLAYER_ID).current_ship
	var fighter_id := fighter.ship_id
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	world.state.arrivals["Raider carrier"].next_tick = 1100
	world.arrivals.server_tick(1100)
	assert_eq(_raider_carriers(world).size(), 2)
	fighter.is_spawning = false
	assert_true(DockingPolicy.bring_aboard(_raider_carriers(world)[1], fighter), "docked in the new one")
	_crash(world)
	var galaxy := _continue()
	assert_eq(_raider_carriers(galaxy).size(), 1, "the new carrier was never saved")
	assert_not_null(_ship(galaxy, fighter_id), "the fighter flies on, as the save had it")
	assert_eq(galaxy.zones.player_character(PLAYER_ID).current_ship.ship_id, fighter_id, "with its pilot")


func _raider_carriers(galaxy: Galaxy) -> Array:
	return galaxy.zones.hyperspace().get_ships().filter(func(s: Ship) -> bool:
			return s.is_capital and s.faction and s.faction.resource_name == "Raiders")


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


## A player logs in to [param galaxy] and enters it aboard the Hyperion, as on their first visit.
func _join(galaxy: Galaxy, player_name: String, password: String) -> Character:
	var player_id := galaxy.state.players.log_in(player_name, password)
	var hyperion := _hyperion(galaxy)
	return galaxy.spawns.enter_world(hyperion, player_name, galaxy.factions.get_by_id(hyperion.faction_id), 0,
			player_id)


func _wallet(galaxy: Galaxy, player_id: int) -> Account:
	return galaxy.state.economy.ledger.account(Account.Owner.PLAYER, player_id)


func test_a_player_who_joined_after_the_save_keeps_their_login_and_starting_money() -> void:
	var world := _world()
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	var player_id := _join(world, "Ivanova", "secret").get_player_id()
	var starting_money := _wallet(world, player_id).balance
	assert_gt(starting_money, 0, "the sandbox gives starting money")
	world.state.economy.ledger.mint(_wallet(world, player_id), 500, "earned")
	_crash(world)
	var galaxy := _continue()
	assert_eq(galaxy.state.players.log_in("Ivanova", "guess"), PlayerRecords.REFUSED, "her password is kept")
	assert_eq(galaxy.state.players.log_in("Ivanova", "secret"), player_id, "the same player")
	assert_not_null(galaxy.zones.player_character(player_id), "whose character is waiting")
	assert_eq(_wallet(galaxy, player_id).balance, starting_money,
			"her starting money, not what she earned: money is only in saves")
	# And only once: another crash, then a restart, gives no more.
	_save_at(galaxy, 1200)
	_crash(galaxy)
	assert_eq(_wallet(_continue(), player_id).balance, starting_money)


func test_someone_else_logging_in_first_does_not_get_a_late_joiners_character() -> void:
	var world := _world()
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	var player_id := _join(world, "Ivanova", "secret").get_player_id()
	_crash(world)
	var galaxy := _continue()
	var other := galaxy.state.players.log_in("Garibaldi", "jack")
	assert_ne(other, player_id)
	assert_null(galaxy.zones.player_character(other), "a new player with no character")


func test_a_late_joiner_who_died_keeps_their_login() -> void:
	var world := _world()
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	var ivanova := _join(world, "Ivanova", "secret")
	var player_id := ivanova.get_player_id()
	world.saver.note_death(ivanova)
	_crash(world)
	var players := _continue().state.players
	assert_eq(players.log_in("Ivanova", "guess"), PlayerRecords.REFUSED, "still her name and password")
	assert_eq(players.log_in("Ivanova", "secret"), player_id)


func test_a_journalled_character_without_a_login_is_nobody_elses() -> void:
	# A crash before logins were journalled. The menu's host logs in to the loaded save
	# before its world is continued (entry), so the load itself must keep the ID taken.
	var world := _world()
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	_spawn_ivanova(world)  # Player 3, with no login record.
	_crash(world)
	assert_eq(WorldSave.load_from(store).players.log_in("Garibaldi", "jack"), PLAYER_ID + 1)


func test_a_wallet_in_the_save_gets_no_more_starting_money() -> void:
	var world := _world()
	var player_id := _join(world, "Ivanova", "secret").get_player_id()
	var wallet := _wallet(world, player_id)
	var elsewhere := world.state.economy.ledger.account(Account.Owner.PLAYER, 99)
	assert_true(world.state.economy.ledger.transfer(wallet, elsewhere, wallet.balance, "spent"))
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	_launch_player(world, player_id)
	_crash(world)
	assert_eq(_wallet(_continue(), player_id).balance, 0, "spent is spent")


func _launch_player(galaxy: Galaxy, player_id: int) -> void:
	assert_eq(ShipLaunch.launch(_hyperion(galaxy), galaxy.zones.player_character(player_id), galaxy.ids), "")
