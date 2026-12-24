extends GutTest
## What a world's cargo holds have is saved with its money (after economy slice
## 3): cargo bought, the credits paid and the station's stock come back from the
## same moment, after a shutdown and after a crash (freed with no save).

const PLAYER_ID := 3
const WATER := &"b5:water"
const SHOP := &"b5:ea_trade_station"
## A Starfury with a hold and a docking port: small, and it can dock to trade.
const TRADER := &"test:trader"

var store: SaveStore


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	NetworkTime._tick = 0
	assert_true(Content.registry.register(TRADER, &"ship", "res://tests/unit/fixtures/trader.tscn"))


func after_each() -> void:
	store.close()
	Content.registry._entries.erase(TRADER)  # The game's registry: other tests share it.
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _galaxy() -> Galaxy:
	var galaxy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	return galaxy


## A new sandbox world, saved in the test's store.
func _world() -> Galaxy:
	var galaxy := _galaxy()
	assert_true(galaxy.start_new_world())
	galaxy.saver.store = store
	return galaxy


func _ship_of(galaxy: Galaxy, content_id: StringName) -> Ship:
	for system in galaxy.zones.systems():
		for ship in system.get_ships():
			if Content.registry.id_of(ship.scene_file_path) == content_id:
				return ship
	return null


func _hold(ship: Ship) -> CargoHold:
	return ship.get_component(CargoHold) as CargoHold


func _market(galaxy: Galaxy) -> Market:
	return _ship_of(galaxy, SHOP).get_component(Market) as Market


func _wallet(galaxy: Galaxy) -> Account:
	return galaxy.state.economy.ledger.account(Account.Owner.PLAYER, PLAYER_ID)


## [param galaxy]'s player at the controls of a trader held at the trade station's dock.
func _trader(galaxy: Galaxy) -> Character:
	var shop := _ship_of(galaxy, SHOP)
	var trader := Content.instantiate(TRADER) as Ship
	trader.ship_id = galaxy.ids.next_ship()
	System.find_for(shop).add_ship(trader)
	trader.faction_id = shop.faction_id
	var pilot := galaxy.spawns.enter_world(trader, "Zack", shop.faction, 0, PLAYER_ID)
	(trader.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	trader.docking.dock_at(shop.get_node("CapitalDock"), NetworkTime.tick)
	return pilot


func _buy(galaxy: Galaxy, pilot: Character, count: int) -> void:
	assert_eq(_market(galaxy).trade(pilot, WATER, count, false, 1_000_000), "", "bought")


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


## The trader's money, cargo, and the station's stock and money: what a trade moves.
func _books(galaxy: Galaxy) -> Dictionary:
	return {"wallet": _wallet(galaxy).balance, "aboard": _hold(_ship_of(galaxy, TRADER)).units(WATER),
			"stock": _market(galaxy).stock(WATER), "fund": _market(galaxy).fund().balance}


func test_bought_cargo_its_price_and_the_stations_stock_come_back() -> void:
	var world := _world()
	var full := _market(world).stock(WATER)
	var pilot := _trader(world)
	var money := _wallet(world).balance
	_buy(world, pilot, 7)
	var before := _books(world)
	assert_eq(before.aboard, 7)
	assert_eq(before.stock, full - 7)
	assert_lt(before.wallet, money)
	assert_eq(world.saver.save_now(), OK)
	_stop(world)

	var galaxy := _continue()
	assert_eq(_books(galaxy), before)
	assert_eq(_market(galaxy).target(WATER), 6000, "still trades it: targets come from the scenario")


func test_a_crash_takes_cargo_and_money_back_to_the_same_save() -> void:
	var world := _world()
	var pilot := _trader(world)
	_buy(world, pilot, 7)
	var saved := _books(world)
	assert_eq(world.saver.save_now(), OK)
	_buy(world, pilot, 5)
	world.saver.note(pilot, &"spawn")  # A journalled event later than both: it carries no cargo.
	_stop(world)

	assert_eq(_books(_continue()), saved, "the later purchase never happened, on either side")


func test_a_sold_out_good_stays_sold_out() -> void:
	var world := _world()
	_market(world).hold.remove(WATER, _market(world).stock(WATER))
	assert_eq(world.saver.save_now(), OK)
	_stop(world)
	var galaxy := _continue()
	assert_eq(_market(galaxy).stock(WATER), 0, "not filled again")
	assert_gt(_market(galaxy).stock(&"b5:foodstuffs"), 0, "the rest as it was")
	_market(galaxy).hold.remove(&"b5:foodstuffs", 1_000_000)
	_market(galaxy).hold.remove(&"b5:luxury_foods", 1_000_000)
	assert_eq(galaxy.saver.save_now(), OK)
	_stop(galaxy)
	assert_eq(_market(_continue()).hold.goods().size(), 0, "nor when it holds nothing at all")


func test_a_save_from_before_holds_opens_with_the_scenarios_stock() -> void:
	var world := _world()
	var full := _market(world).stock(WATER)
	_market(world).hold.remove(WATER, 100)
	assert_eq(world.saver.save_now(), OK)
	_stop(world)
	var undo := [["DROP TABLE object_cargo"]]
	for column in ["qx", "qy", "qz", "qw"]:  # Format 7's.
		undo.append(["ALTER TABLE object_rails DROP COLUMN " + column])
	undo.append(store.version_statement(5))
	assert_eq(store.transaction(undo), OK)
	assert_eq(WorldSave.migrate(store), OK)
	assert_eq(store.get_version(), WorldSave.FORMAT_VERSION)
	assert_eq(_market(_continue()).stock(WATER), full, "as that game did")


func test_a_good_whose_mod_is_gone_stays_in_the_save() -> void:
	var world := _world()
	var pilot := _trader(world)
	_buy(world, pilot, 7)
	var id := _ship_of(world, TRADER).ship_id
	_hold(_ship_of(world, TRADER)).set_target(&"b5:foodstuffs", 1)  # Saved as run out: not supplied again.
	assert_eq(world.saver.save_now(), OK)
	_stop(world)
	assert_eq(store.execute("INSERT INTO object_cargo (object_id, good_id, units) VALUES (?, 'gone:spice', 40)", [id]), OK)

	var galaxy := _continue()  # GUT fails this test on any error.
	var hold := _hold(_ship_of(galaxy, TRADER))
	assert_eq(hold.goods(), [WATER] as Array[StringName], "nobody sees it")
	assert_almost_eq(hold.used_m3(), 7 * Content.registry.good(WATER).volume_m3, 0.001, "it takes no room")
	hold.remove(WATER, 7)
	assert_eq(galaxy.saver.save_now(), OK)
	var kept := "SELECT good_id, units FROM object_cargo WHERE object_id = ? AND units > 0"
	assert_eq(store.query(kept, [id]), [{"good_id": "gone:spice", "units": 40}], "kept for when its mod is back")
	galaxy.saver.objects.forget()
	assert_eq(galaxy.saver.save_now(), OK)
	assert_eq(store.query(kept, [id]).size(), 1, "by a full rewrite too")


## Cargo sold or carried off after the save can't be known after a crash, and its
## money is the save's: the craft comes back with it, its pilot at the controls.
func test_a_craft_saved_with_cargo_is_not_lost_when_a_later_dock_ended_it() -> void:
	var world := _world()
	var pilot := _trader(world)
	var craft := pilot.current_ship
	var id := craft.ship_id
	_hold(craft).add(WATER, 9)
	NetworkTime._tick = 1000
	assert_eq(world.saver.save_now(), OK)
	NetworkTime._tick = 1100
	assert_true(DockingPolicy.bring_aboard(_ship_of(world, SHOP), craft))
	_stop(world)

	var galaxy := _continue()
	var back := _ship_of(galaxy, TRADER)
	assert_not_null(back, "the craft is back")
	if back == null:
		return
	assert_eq(back.ship_id, id)
	assert_eq(_hold(back).units(WATER), 9)
	var zack := galaxy.zones.player_character(PLAYER_ID)
	assert_eq(zack.current_ship, back, "its pilot too")
	assert_eq(zack.current_console, back.get_node("Consoles/Cockpit"), "at its controls")
