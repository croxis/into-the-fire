extends GutTest
## Hangars slice 2 (#45): the ships kept in hangars (ShipStorage) are saved and
## come back with the world, each once, in its hangar (never flying), with its
## damage, cargo and the spaces kept for its ships that are out. An older save
## with no hangar rows gets the scenario's starting stock. After a crash (the
## galaxy freed with no save), a dock or launch after the last save leaves no
## ship twice and none missing.

const PLAYER_ID := 3
const STARFURY := &"b5:aurora_starfury"
const WATER := &"b5:water"

var store: SaveStore
var galaxies: Array[Galaxy] = []


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	NetworkTime._tick = 0


func after_each() -> void:
	for galaxy in galaxies:
		if is_instance_valid(galaxy):
			galaxy.saver.store = null  # Not saved again as it is freed, after the store closes.
	galaxies.clear()
	store.close()
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _galaxy() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxies.append(galaxy)
	return galaxy


## A new sandbox world, saved in the test's store.
func _world() -> Galaxy:
	var galaxy := _galaxy()
	assert_true(galaxy.start_new_world())
	galaxy.saver.store = store
	return galaxy


func _save_at(galaxy: Galaxy, tick: int) -> void:
	NetworkTime._tick = tick
	assert_eq(galaxy.saver.save_now(), OK)


## A clean stop after a save, or a crash with none: the galaxy goes either way.
func _stop(galaxy: Galaxy) -> void:
	assert_eq(store.flush(), OK)
	galaxy.saver.store = null
	remove_child(galaxy)
	galaxy.free()


func _continue() -> Galaxy:
	var galaxy := _galaxy()
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	galaxy.saver.store = store
	return galaxy


func _b5(galaxy: Galaxy) -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if Content.registry.id_of(ship.scene_file_path) == &"b5:babylon_5":
				return ship
	return null


func _cobra(galaxy: Galaxy) -> ShipStorage:
	return _b5(galaxy).get_component(ShipStorage) as ShipStorage


func _ship(galaxy: Galaxy, ship_id: int) -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.ship_id == ship_id and not ship.is_queued_for_deletion():
				return ship
	return null


func _flying_starfuries(galaxy: Galaxy) -> Array[int]:
	var out: Array[int] = []
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if Content.registry.id_of(ship.scene_file_path) == STARFURY and not ship.is_queued_for_deletion():
				out.append(ship.ship_id)
	return out


func _stored_ids(hangar: ShipStorage) -> Array[int]:
	var out: Array[int] = []
	for r in hangar.stored():
		out.append(r.object_id)
	return out


## Ivanova enters the world aboard Babylon 5, of the Earth Alliance: no military, so she is
## assigned no fighter and takes the oldest, or a shuttle.
func _spawn_ivanova(galaxy: Galaxy) -> Character:
	var b5 := _b5(galaxy)
	var ivanova := galaxy.spawns.enter_world(b5, "Ivanova", galaxy.factions.find_by_name("Earth Alliance"), 0, PLAYER_ID)
	assert_not_null(ivanova)
	return ivanova


## Ivanova launches from Babylon 5's cobra bays; her Starfury.
func _launch(galaxy: Galaxy) -> Ship:
	assert_eq(ShipLaunch.launch(_b5(galaxy), galaxy.zones.player_character(PLAYER_ID), galaxy.ids), "")
	var fighter := galaxy.zones.player_character(PLAYER_ID).current_ship
	fighter.is_spawning = false  # Clear of the bay, as ShipLaunch's timer makes it.
	return fighter


## [param fighter] docks with Babylon 5 (now, as the policy would: Babylon 5 rides
## its rails at 2.7 km/s, which a fighter left in place can't match).
func _dock(galaxy: Galaxy, fighter: Ship) -> void:
	assert_true(DockingPolicy.bring_aboard(_b5(galaxy), fighter), "docked")


func test_stored_ships_come_back_once_with_damage_cargo_and_reserved_spaces() -> void:
	var world := _world()
	_spawn_ivanova(world)
	var out_id := _launch(world).ship_id
	var cobra := _cobra(world)
	assert_eq(cobra.stored().size(), 27)
	var damaged := cobra.stored()[3]
	damaged.health = ObjectRecord.Hull.new()
	damaged.health.hull = 40
	damaged.health.system_points = PackedFloat32Array([1.5, 2.5])
	damaged.cargo = ObjectRecord.Cargo.new()
	damaged.cargo.units[WATER] = 3
	_save_at(world, 1000)
	var ids := _stored_ids(cobra)
	assert_false(0 in ids, "a save gives every stored ship an ID")
	var damaged_id := damaged.object_id
	_stop(world)

	var galaxy := _continue()
	var back := _cobra(galaxy)
	assert_eq(_stored_ids(back), ids, "each one back, once, in its order")
	assert_eq(back.based_out(), [out_id] as Array[int], "her Starfury's space is still kept")
	assert_eq(_flying_starfuries(galaxy), [out_id] as Array[int], "no stored ship flies")
	var again: ObjectRecord = back.stored()[3]
	assert_eq(again.object_id, damaged_id)
	assert_eq(again.health.hull, 40, "its damage")
	assert_eq(Array(again.health.system_points), [1.5, 2.5])
	assert_eq(again.cargo.units, {WATER: 3} as Dictionary[StringName, int], "its cargo")
	assert_gt(galaxy.ids.next_ship(), ids.max(), "no stored ship's ID is handed out again")
	_ship(galaxy, out_id).destroy()
	assert_eq(back.based_out(), [] as Array[int], "its space goes when it is lost, as before the restart")

	# And saved again (a full rewrite too), nothing doubles.
	galaxy.saver.objects.forget()
	_save_at(galaxy, 2000)
	_stop(galaxy)
	assert_eq(_stored_ids(_cobra(_continue())), ids)


func test_a_stored_ship_launches_after_a_restart_as_itself() -> void:
	var world := _world()
	_spawn_ivanova(world)
	_save_at(world, 1000)
	var first := _cobra(world).stored()[0].object_id
	_stop(world)
	var galaxy := _continue()
	var fighter := _launch(galaxy)
	assert_eq(fighter.ship_id, first, "the oldest, with the ID its save gave it")
	assert_eq(_cobra(galaxy).stored().size(), 27)


func test_an_older_save_gets_the_starting_stock() -> void:
	var world := _world()
	_spawn_ivanova(world)
	_launch(world)  # 27 kept: the older save must not take that as its stock.
	_save_at(world, 1000)
	_stop(world)
	var undo := []
	for table in ["object_hull", "object_systems", "object_cargo", "objects"]:
		undo.append(["DELETE FROM %s WHERE %s IN (SELECT object_id FROM object_stowed)"
				% [table, "id" if table == "objects" else "object_id"]])
	for table in ["object_stowed", "object_hangars", "object_hangar_out"]:
		undo.append(["DROP TABLE " + table])
	undo.append(store.version_statement(7))
	assert_eq(store.transaction(undo), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)
	assert_eq(_cobra(_continue()).stored().size(), 28, "the scenario's 28 Starfuries")


func test_a_new_world_is_stocked_once() -> void:
	var world := _world()
	_save_at(world, 1000)
	_stop(world)
	var galaxy := _continue()
	assert_eq(_cobra(galaxy).stored().size(), 28, "the save's 28, not 28 more")
	assert_eq(_flying_starfuries(galaxy), [] as Array[int])


func test_a_launch_after_the_save_puts_the_ship_back_in_its_hangar() -> void:
	var world := _world()
	_spawn_ivanova(world)
	_save_at(world, 1000)
	var ids := _stored_ids(_cobra(world))
	NetworkTime._tick = 1100
	var fighter_id := _launch(world).ship_id
	_stop(world)  # A crash.
	var galaxy := _continue()
	assert_eq(galaxy.zones.player_character(PLAYER_ID).current_ship, _b5(galaxy), "back aboard (owner)")
	assert_eq(_stored_ids(_cobra(galaxy)), ids, "its ship kept, as saved")
	assert_true(fighter_id in ids)
	assert_eq(_flying_starfuries(galaxy), [] as Array[int], "not flying as well")
	assert_eq(_cobra(galaxy).based_out(), [] as Array[int])


func test_a_dock_after_the_save_keeps_the_ship_in_its_hangar() -> void:
	var world := _world()
	_spawn_ivanova(world)
	var fighter := _launch(world)
	var fighter_id := fighter.ship_id
	fighter.health = 55
	_save_at(world, 1000)
	NetworkTime._tick = 1100
	_dock(world, fighter)
	_stop(world)  # A crash.
	var galaxy := _continue()
	var cobra := _cobra(galaxy)
	assert_eq(galaxy.zones.player_character(PLAYER_ID).current_ship, _b5(galaxy), "aboard")
	assert_eq(_flying_starfuries(galaxy), [] as Array[int], "not left flying")
	assert_eq(_stored_ids(cobra).count(fighter_id), 1, "kept, once: not lost with the dock")
	assert_eq(cobra.stored().size(), 28)
	assert_eq(cobra.based_out(), [] as Array[int], "home: its kept space is its space again")
	assert_eq(cobra.stored()[-1].health.hull, 55, "as the save had it")
	_save_at(galaxy, 2000)
	_stop(galaxy)
	assert_eq(_stored_ids(_cobra(_continue())).count(fighter_id), 1, "and saved so")


func test_a_dock_and_a_launch_after_the_save_leave_no_ship_twice() -> void:
	var world := _world()
	_spawn_ivanova(world)
	var fighter := _launch(world)
	var fighter_id := fighter.ship_id
	_save_at(world, 1000)
	var ids := _stored_ids(_cobra(world))
	NetworkTime._tick = 1100
	_dock(world, fighter)
	await wait_physics_frames(1)  # The docked node goes.
	NetworkTime._tick = 1200
	var second_id := _launch(world).ship_id  # The oldest kept, not the one just docked.
	_stop(world)  # A crash.
	var galaxy := _continue()
	assert_eq(galaxy.zones.player_character(PLAYER_ID).current_ship, _b5(galaxy), "back aboard")
	var all := _stored_ids(_cobra(galaxy)) + _flying_starfuries(galaxy)
	assert_eq(all.count(fighter_id), 1, "the first, once")
	assert_eq(all.count(second_id), 1, "the second, once")
	assert_eq(_stored_ids(_cobra(galaxy)), ids, "the hangar as saved")


## Hangars slice 3 (#46): who owns a ship, who flies it and where it is based
## are saved, for ships flying and ships kept in hangars.
func test_ownership_survives_a_save_and_reload() -> void:
	var world := _world()
	_spawn_ivanova(world)
	var fighter := _launch(world)
	var b5_id := _b5(world).ship_id
	assert_eq(fighter.ownership.owner_faction_id, _b5(world).faction_id, "a stocked Starfury is B5's side's")
	assert_eq(fighter.ownership.home_id, b5_id, "based at Babylon 5")
	fighter.ownership.assigned_pilot_id = 77
	fighter.ownership.allowed = PackedInt64Array([5, 9])
	var kept: ObjectRecord = _cobra(world).stored()[2]
	kept.ownership = ShipOwnership.for_pilot(42)
	kept.ownership.home_id = b5_id
	kept.ownership.allowed = PackedInt64Array([8])
	_save_at(world, 1000)
	var kept_id := kept.object_id
	var flying_id := fighter.ship_id
	_stop(world)

	var galaxy := _continue()
	var flying := _ship(galaxy, flying_id).ownership
	assert_eq(flying.owner_faction_id, _b5(galaxy).faction_id)
	assert_eq(flying.assigned_pilot_id, 77)
	assert_eq(flying.home_id, b5_id)
	assert_eq(Array(flying.allowed), [5, 9])
	var again: ObjectRecord = _cobra(galaxy).stored()[2]
	assert_eq(again.object_id, kept_id)
	assert_true(again.ownership.is_private())
	assert_eq(again.ownership.owner_pilot_id, 42)
	assert_eq(again.ownership.home_id, b5_id)
	assert_eq(Array(again.ownership.allowed), [8])
	assert_null(_cobra(galaxy).stored()[0].ownership, "never set: its carrier's side's, as before")


func test_a_save_from_before_ownership_loads_with_none() -> void:
	var world := _world()
	_spawn_ivanova(world)
	var flying_id := _launch(world).ship_id
	_save_at(world, 1000)
	_stop(world)
	assert_eq(store.transaction([["DROP TABLE object_owner"], ["DROP TABLE object_access"],
			store.version_statement(8)]), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)
	var galaxy := _continue()
	assert_null(_ship(galaxy, flying_id).ownership, "unknown: its faction's, nobody assigned")
	assert_eq(_cobra(galaxy).stored().size(), 27)


## Economy slice 7a (#35): a ship's captain, its access and its crew list are
## saved; a save from before them loads with none (anyone of the side, as then).
func test_captain_and_access_survive_a_save_and_reload() -> void:
	var world := _world()
	var b5 := _b5(world)
	b5.ownership = ShipOwnership.for_faction(b5.faction_id)
	b5.ownership.captain_pilot_id = 31
	b5.ownership.access = ShipOwnership.Access.RANK
	b5.ownership.access_min_rank = 2
	b5.ownership.allowed = PackedInt64Array([12])
	_save_at(world, 1000)
	_stop(world)

	var o := _b5(_continue()).ownership
	assert_eq(o.captain_pilot_id, 31)
	assert_eq(o.access, ShipOwnership.Access.RANK)
	assert_eq(o.access_min_rank, 2)
	assert_eq(Array(o.allowed), [12])


func test_a_save_from_before_captains_loads_with_faction_access() -> void:
	var world := _world()
	var b5 := _b5(world)
	b5.ownership = ShipOwnership.for_faction(b5.faction_id)
	b5.ownership.allowed = PackedInt64Array([12])
	_save_at(world, 1000)
	_stop(world)
	assert_eq(store.transaction([["DROP TABLE object_captain"], store.version_statement(12)]), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)
	var o := _b5(_continue()).ownership
	assert_eq(o.captain_pilot_id, 0, "none yet: found when asked")
	assert_eq(o.access, ShipOwnership.Access.FACTION)
	assert_eq(Array(o.allowed), [12], "the owner rows as they were")


## Owner 2026-12-22: a player's own ship, and the players let fly a ship, are
## kept by player ID, which outlives each life (format 14).
func test_a_players_ship_and_the_players_let_in_survive_a_save() -> void:
	var world := _world()
	var ivanova := _spawn_ivanova(world)
	var kept: ObjectRecord = _cobra(world).stored()[2]
	kept.ownership = ShipOwnership.for_owner(ivanova)
	kept.ownership.allowed_players = PackedInt64Array([9])
	_save_at(world, 1000)
	var kept_id := kept.object_id
	_stop(world)
	var again: ObjectRecord = _cobra(_continue()).stored()[2]
	assert_eq(again.object_id, kept_id)
	assert_eq(again.ownership.owner_player_id, PLAYER_ID)
	assert_eq(again.ownership.owner_pilot_id, 0)
	assert_eq(Array(again.ownership.allowed_players), [9])


func test_a_save_from_before_player_owners_gives_a_players_ships_to_the_player() -> void:
	var world := _world()
	var ivanova := _spawn_ivanova(world)
	var mine: ObjectRecord = _cobra(world).stored()[2]
	mine.ownership = ShipOwnership.for_owner(ivanova)
	mine.ownership.allowed_players = PackedInt64Array([PLAYER_ID])
	var npcs: ObjectRecord = _cobra(world).stored()[3]
	npcs.ownership = ShipOwnership.for_pilot(4242)  # No player's.
	npcs.ownership.allowed = PackedInt64Array([4243])
	_save_at(world, 1000)
	var pilot := ivanova.pilot_id
	_stop(world)
	# As format 13 kept them: by the character's pilot ID.
	assert_eq(store.transaction([
		["UPDATE object_owner SET owner_pilot_id = ? WHERE object_id = ?", [pilot, mine.object_id]],
		["INSERT INTO object_access (object_id, pilot_id) VALUES (?, ?)", [mine.object_id, pilot]],
		["DROP TABLE object_owner_player"], ["DROP TABLE object_access_players"],
		store.version_statement(13)]), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)
	var cobra := _cobra(_continue())
	var o := cobra.stored()[2].ownership
	assert_eq(o.owner_player_id, PLAYER_ID, "the player who was that character")
	assert_eq(o.owner_pilot_id, 0)
	assert_eq(Array(o.allowed_players), [PLAYER_ID])
	assert_eq(Array(o.allowed), [], "moved, not copied")
	var n := cobra.stored()[3].ownership
	assert_eq(n.owner_pilot_id, 4242, "an NPC's stays its character's")
	assert_eq(Array(n.allowed), [4243])


func _main(galaxy: Galaxy) -> ShipStorage:
	return _b5(galaxy).get_node("MainHangar") as ShipStorage


## What Babylon 5's main hangar holds in a new world: the scenario's stock that
## the cobra bays have no room or no berth for (economy 7c, #35: 2 Starfuries,
## 6 cargo shuttles).
const MAIN_STOCK := 8


## The record [param id] in [param hangar]; null if not there.
func _kept(hangar: ShipStorage, id: int) -> ObjectRecord:
	for r in hangar.stored():
		if r.object_id == id:
			return r
	return null


## A cargo shuttle of Babylon 5's side, carrying [param water], docks there:
## kept in the main hangar (#47). Its ID.
func _stow_shuttle(galaxy: Galaxy, water := 25) -> int:
	var b5 := _b5(galaxy)
	var shuttle: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
	shuttle.ship_id = galaxy.ids.next_ship()
	b5.get_current_system().add_ship(shuttle)
	shuttle.faction_id = b5.faction_id
	shuttle.cargo.add(WATER, water)
	_dock(galaxy, shuttle)
	assert_not_null(_kept(_main(galaxy), shuttle.ship_id), "in the main hangar")
	return shuttle.ship_id


func test_the_main_hangar_is_saved_like_the_cobra_bays() -> void:
	var world := _world()
	var id := _stow_shuttle(world)
	_save_at(world, 1000)
	_stop(world)
	var galaxy := _continue()
	var main := _main(galaxy)
	assert_eq(main.stored().size(), MAIN_STOCK + 1, "back in the main hangar, with its stock")
	assert_not_null(_kept(main, id))
	assert_eq(_kept(main, id).cargo.units, {WATER: 25} as Dictionary[StringName, int], "its cargo")
	assert_eq(_cobra(galaxy).stored().size(), 28, "the cobra bays as saved")
	assert_null(_ship(galaxy, id), "not flying")


func test_a_save_from_before_the_main_hangar_loads_with_it_stocked_as_new() -> void:
	var world := _world()
	_spawn_ivanova(world)
	_launch(world)
	_save_at(world, 1000)
	_stop(world)
	# A slice 3 save names only the cobra bays.
	assert_eq(store.transaction([["DELETE FROM object_hangars WHERE hangar = 'MainHangar'"]]), OK)
	var galaxy := _continue()
	assert_eq(_main(galaxy).stored().size(), MAIN_STOCK, "stocked as it starts in a new world")
	assert_eq(_main(galaxy).based_out(), [] as Array[int])
	assert_eq(_cobra(galaxy).stored().size(), 27, "the cobra bays as saved")


## [param minutes] economy minutes pass at Babylon 5 (HangarUpkeep, #48).
func _upkeep(galaxy: Galaxy, minutes: int) -> void:
	for i in minutes:
		galaxy.economy_tick.zone_ticked.emit(_b5(galaxy).get_current_system(), 60.0)


func _b5_fund(galaxy: Galaxy) -> Account:
	return galaxy.state.economy.ledger.account(Account.Owner.STATION, _b5(galaxy).ship_id,
			Account.FUND_OPERATING)


func test_replacements_and_repairs_survive_a_save_and_reload() -> void:
	var world := _world()
	_spawn_ivanova(world)
	_launch(world).destroy()  # Ivanova respawns aboard a carrier (military respawns are free).
	var b5 := _b5(world)
	var pilot := b5.spawn_crew(Character.pilot_data("Alpha", b5.faction_id, 0, world.ids.next_pilot()))
	assert_eq(ShipLaunch.launch(b5, pilot, world.ids), "", "an NPC launches too")
	for ship in b5.get_current_system().get_ships():
		if ship.is_spawning and not ship.is_queued_for_deletion():
			ship.destroy()  # Its Starfury, just out.
	var cobra := _cobra(world)
	assert_eq(cobra.replacements().size(), 2, "two on the way")
	var damaged := cobra.stored()[0]
	damaged.health = ObjectRecord.Hull.new()
	damaged.health.hull = 40
	_upkeep(world, 3)
	var hull := damaged.health.hull
	assert_gt(hull, 40, "being mended")
	var balance := _b5_fund(world).balance
	_save_at(world, 1000)
	var damaged_id := damaged.object_id
	_stop(world)

	var galaxy := _continue()
	var back := _cobra(galaxy)
	assert_eq(back.replacements().size(), 2, "both still on the way")
	assert_true(back.replacements()[0].paid, "the first paid for")
	assert_eq(back.replacements()[0].elapsed, 180.0, "3 minutes into it")
	assert_false(back.replacements()[1].paid, "the second not yet")
	assert_eq(back.spaces_used(), 28, "their spaces still kept")
	assert_eq(_b5_fund(galaxy).balance, balance, "the money as saved")
	assert_eq(back.stored()[0].object_id, damaged_id)
	assert_eq(back.stored()[0].health.hull, hull, "its repair so far")
	var stored := back.stored().size()
	_upkeep(galaxy, 7)
	assert_eq(back.stored().size(), stored + 1, "the first in at 10 minutes, counting before the restart")
	assert_eq(back.replacements().size(), 1)
	assert_true(back.replacements()[0].paid, "the second started")


func test_a_save_from_before_replacements_loads_with_none_on_the_way() -> void:
	var world := _world()
	_spawn_ivanova(world)
	_launch(world)
	_save_at(world, 1000)
	_stop(world)
	assert_eq(store.transaction([["DROP TABLE object_hangar_replacing"], store.version_statement(10)]), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)
	var galaxy := _continue()
	assert_eq(_cobra(galaxy).replacements().size(), 0)
	assert_eq(_cobra(galaxy).stored().size(), 27)


## Ivanova, aboard Babylon 5, buys [param count] water into the kept shuttle
## [param id] (hangars #49).
func _buy_into(galaxy: Galaxy, id: int, count: int) -> void:
	var market := _b5(galaxy).get_component(Market) as Market
	var ivanova := galaxy.zones.player_character(PLAYER_ID)
	galaxy.state.economy.ledger.mint(galaxy.state.economy.wallet_of(ivanova), 5000, "test")
	assert_eq(market.trade(ivanova, WATER, count, false, 1_000_000, false, id), "")


func _wallet_of_ivanova(galaxy: Galaxy) -> int:
	return galaxy.state.economy.ledger.account(Account.Owner.PLAYER, PLAYER_ID).balance


func test_a_trade_with_a_stored_ship_survives_a_save_and_a_crash_after_it() -> void:
	var world := _world()
	_spawn_ivanova(world)
	var id := _stow_shuttle(world)
	_buy_into(world, id, 10)
	var wallet := _wallet_of_ivanova(world)
	_save_at(world, 1000)
	_stop(world)  # A crash after the save: the galaxy goes, unsaved again.
	var galaxy := _continue()
	assert_eq(_kept(_main(galaxy), id).cargo.units[WATER], 35, "the bought water kept aboard")
	assert_eq(_wallet_of_ivanova(galaxy), wallet, "and paid for, once")


func test_a_trade_after_the_last_save_is_lost_whole_in_a_crash() -> void:
	var world := _world()
	_spawn_ivanova(world)
	var id := _stow_shuttle(world)
	_save_at(world, 1000)
	var wallet := _wallet_of_ivanova(world)
	_buy_into(world, id, 10)
	_stop(world)  # A crash with no save since the trade.
	var galaxy := _continue()
	assert_eq(_kept(_main(galaxy), id).cargo.units[WATER], 25, "the water as saved")
	assert_eq(_wallet_of_ivanova(galaxy), wallet, "the money as saved: neither half of the trade")


## A fighter lent to a Raider who started under cover (#59, UndercoverStart).
func test_a_lent_fighter_comes_back_theirs_and_hacked() -> void:
	var first := _world()
	var raiders := first.factions.find_by_name("Raiders")
	var io := _named(first, "Io Trade Station")
	var spy := first.spawns.enter_world(io, "Spy", raiders, 0, PLAYER_ID)
	var pilot_id := spy.pilot_id
	_save_at(first, 100)
	_stop(first)
	var second := _continue()
	io = _named(second, "Io Trade Station")
	var lent := ShipStorage.all_of(io)[0].stored().filter(func(r: ObjectRecord) -> bool:
			return r.content_id == &"b5:raider_fighter")
	assert_eq(lent.size(), 1)
	if lent.size() != 1:
		return
	var o: ShipOwnership = lent[0].ownership
	assert_eq(o.owner_faction_id, second.factions.find_by_name("Raiders").faction_id)
	assert_eq(o.assigned_pilot_id, pilot_id)
	assert_true(PLAYER_ID in o.allowed_players)
	assert_not_null(lent[0].transponder)
	if lent[0].transponder:
		assert_eq(lent[0].transponder.faction_id, io.faction_id)


func _named(galaxy: Galaxy, ship_name: String) -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if ship.name == ship_name:
				return ship
	return null
