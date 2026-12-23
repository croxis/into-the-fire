extends GutTest
## NPC freighters, slice 1 (#63): a CARGO_RUN goes on after a save and a restart,
## from wherever it was: aboard, or in flight with the goods in the shuttle. The
## Testbox's own Ganymede station, its pilots and its shuttles.

const FOOD := &"b5:foodstuffs"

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


func _world() -> Galaxy:
	var galaxy := _galaxy()
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())
	galaxy.saver.store = store
	return galaxy


## Saves [param galaxy], stops it, and boots the save.
func _restart(galaxy: Galaxy, tick: int) -> Galaxy:
	NetworkTime._tick = tick
	assert_eq(galaxy.saver.save_now(), OK)
	assert_eq(store.flush(), OK)
	galaxy.saver.store = null
	remove_child(galaxy)
	galaxy.free()
	var back := _galaxy()
	assert_true(back.continue_world(WorldSave.load_from(store)))
	back.saver.store = store
	return back


func _station(galaxy: Galaxy, place: String) -> Ship:
	return galaxy.zones.system_for_content(&"b5:sol_system").get_node("ships/%s Trade Station" % place) as Ship


func _market(s: Ship) -> Market:
	return s.get_component(Market) as Market


func _think(galaxy: Galaxy, pilot_id: int) -> bool:
	var pilot := galaxy.zones.character_by_pilot_id(pilot_id)
	return CargoRun.work_aboard(pilot, galaxy, CargoRun.held_by(pilot, galaxy))


func test_a_run_goes_on_after_a_restart_aboard_and_in_flight() -> void:
	var galaxy := _world()
	var home := _station(galaxy, "Ganymede")
	var pilot := CargoRun.free_pilot(galaxy, home)
	var id := pilot.pilot_id
	var had := _market(home).stock(FOOD)
	assert_not_null(CargoRun.assign(galaxy, 0, home, pilot, home, _station(galaxy, "Callisto"), FOOD, 50))
	TakeOrders.claim(pilot, galaxy)
	assert_true(_think(galaxy, id), "loads")

	galaxy = _restart(galaxy, 1000)  # Loaded, still in the hangar.
	home = _station(galaxy, "Ganymede")
	pilot = galaxy.zones.character_by_pilot_id(id)
	var run := CargoRun.held_by(pilot, galaxy)
	assert_not_null(run, "still its run")
	assert_eq(run.params.step, CargoRun.Step.SELL)
	assert_eq(_market(home).stock(FOOD), had - 50, "loaded once")
	assert_eq(CargoRun.craft_in(home, run).cargo.units[FOOD], 50)
	assert_false(_think(galaxy, id), "off it goes")
	assert_eq(CrewOrders.launch_for_orders(pilot, galaxy), "")
	var shuttle := galaxy.zones.character_by_pilot_id(id).current_ship
	shuttle.is_spawning = false

	galaxy = _restart(galaxy, 2000)  # In flight.
	home = _station(galaxy, "Ganymede")
	var other := _station(galaxy, "Callisto")
	pilot = galaxy.zones.character_by_pilot_id(id)
	run = CargoRun.held_by(pilot, galaxy)
	assert_not_null(run, "still its run")
	shuttle = pilot.current_ship
	assert_eq(shuttle.ship_id, run.params.craft_id, "still in its shuttle")
	assert_true(pilot.ai_pilot != null and pilot.current_console != null, "at its helm")
	assert_eq(shuttle.cargo.units(FOOD), 50)
	assert_eq(CargoRun.destination(galaxy, run), other)
	assert_eq(CargoRun.trouble(shuttle, run, galaxy), "")
	var before := _market(other).stock(FOOD)
	var fund := _market(home).fund().balance
	assert_true(DockingPolicy.bring_aboard(other, shuttle))
	assert_true(_think(galaxy, id), "sells")
	assert_eq(_market(other).stock(FOOD), before + int(run.params.sold))
	assert_gt(int(run.params.sold), 0)
	assert_eq(_market(home).fund().balance, fund + int(run.params.earned))
