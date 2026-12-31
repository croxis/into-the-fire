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
	return TreeRunner.of(preload("res://ai/trees/work_cargo_run.tres"), pilot).tick() == BT.SUCCESS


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


func test_a_station_sends_no_more_than_its_fleet_after_a_restart() -> void:
	# The commander counts the orders, which are saved, and the shuttles away stay kept (slice 2).
	var galaxy := _world()
	var home := _station(galaxy, "Io")
	home.cargo.set_target(&"b5:water", 100_000)
	home.cargo.add(&"b5:water", 90_000)  # Work for all of them.
	(_market(_station(galaxy, "Ganymede"))).hold.set_target(&"b5:water", 100_000)
	galaxy.state.economy.ledger.mint(_market(_station(galaxy, "Ganymede")).fund(), 1_000_000, "test")
	for o in CommanderCargo.runs_of(galaxy, home):
		galaxy.state.objectives.cancel(o.id)
	var ids: Array[int] = []
	for i in 5:
		var run := CommanderCargo.send_one(galaxy, 0, home)
		if run:
			ids.append(run.id)
	assert_eq(ids.size(), 3)
	var id := galaxy.state.objectives.get_objective(ids[0]).assignee_id
	TakeOrders.claim(galaxy.zones.character_by_pilot_id(id), galaxy)
	assert_true(_think(galaxy, id), "loaded")
	assert_eq(CrewOrders.launch_for_orders(galaxy.zones.character_by_pilot_id(id), galaxy), "")
	galaxy.zones.character_by_pilot_id(id).current_ship.is_spawning = false
	assert_eq(CargoRun.away_from(home, &"b5:ea_shuttle_cargo"), 1)

	galaxy = _restart(galaxy, 1000)
	home = _station(galaxy, "Io")
	assert_eq(CommanderCargo.runs_of(galaxy, home).size(), 3)
	assert_eq(CommanderCargo.fleet_limit(home), 3, "from the scenario, at every boot")
	assert_null(CommanderCargo.send_one(galaxy, 0, home))
	assert_eq(CargoRun.away_from(home, &"b5:ea_shuttle_cargo"), 1)


## Slice 3: between two systems, saved in hyperspace, and cut off from home.
func test_a_run_goes_on_after_a_restart_in_hyperspace() -> void:
	const WATER := &"b5:water"
	var galaxy := _world()
	var home := _station(galaxy, "Io")
	for o in CommanderCargo.runs_of(galaxy, home):
		galaxy.state.objectives.cancel(o.id)
	var b5 := galaxy.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5") as Ship
	var pilot := CargoRun.free_pilot(galaxy, home)
	var id := pilot.pilot_id
	assert_not_null(CargoRun.assign(galaxy, 0, home, pilot, home, b5, WATER, 50))
	TakeOrders.claim(pilot, galaxy)
	assert_true(_think(galaxy, id), "loads")
	assert_eq(CrewOrders.launch_for_orders(pilot, galaxy), "")
	var shuttle := galaxy.zones.character_by_pilot_id(id).current_ship
	shuttle.is_spawning = false
	var at := Vector3(0, 0, 40_000)
	ZoneTransfer.move(shuttle, galaxy.zones.hyperspace(), Transform3D(Basis(), at), Vector3(0, 0, 900), Vector3.ZERO)
	shuttle.free()

	galaxy = _restart(galaxy, 1000)
	home = _station(galaxy, "Io")
	b5 = galaxy.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5") as Ship
	pilot = galaxy.zones.character_by_pilot_id(id)
	shuttle = pilot.current_ship
	var run := CargoRun.held_by(pilot, galaxy)
	assert_not_null(run, "still its run")
	assert_eq(System.find_for(shuttle), galaxy.zones.hyperspace())
	assert_almost_eq(shuttle.global_position, at, Vector3.ONE)
	assert_not_null(pilot.current_console, "at its helm")
	assert_eq(shuttle.cargo.units(WATER), 50)
	assert_eq(CargoRun.destination(galaxy, run), b5)
	assert_eq(CargoRun.trouble(shuttle, run, galaxy), "")
	assert_eq((home.get_component(ShipStorage) as ShipStorage).based_out(), [shuttle.ship_id] as Array[int])

	CargoRun.turn_back(galaxy, run, "test")
	galaxy.state.objectives.set_params(run.id, {"shelter": "to_id"})
	galaxy = _restart(galaxy, 2000)
	run = CargoRun.held_by(galaxy.zones.character_by_pilot_id(id), galaxy)
	assert_eq(CargoRun.destination(galaxy, run).name, &"Babylon 5", "it still goes where it can")


func test_an_order_from_before_craft_type_still_runs() -> void:
	var galaxy := _world()
	var home := _station(galaxy, "Ganymede")
	var pilot := CargoRun.free_pilot(galaxy, home)
	var run := CargoRun.assign(galaxy, 0, home, pilot, home, _station(galaxy, "Callisto"), FOOD, 50)
	run.params.erase("craft_type")
	assert_eq(CargoRun.away_from(home, &"b5:ea_shuttle_cargo"), 0)
	TakeOrders.claim(pilot, galaxy)
	assert_true(_think(galaxy, pilot.pilot_id))


func test_a_shuttle_running_from_a_threat_goes_on_running_after_a_restart() -> void:
	# #75: flying to its shelter, then waiting aboard, the run, its goods and its money whole.
	var galaxy := _world()
	var home := _station(galaxy, "Ganymede")
	var pilot := CargoRun.free_pilot(galaxy, home)
	var id := pilot.pilot_id
	assert_not_null(CargoRun.assign(galaxy, 0, home, pilot, home, _station(galaxy, "Callisto"), FOOD, 50))
	TakeOrders.claim(pilot, galaxy)
	assert_true(_think(galaxy, id), "loads")
	assert_eq(CrewOrders.launch_for_orders(pilot, galaxy), "")
	pilot = galaxy.zones.character_by_pilot_id(id)
	var shuttle := pilot.current_ship
	shuttle.is_spawning = false
	shuttle.place(Transform3D(Basis(), home.global_position + Vector3(0, 0, 30_000)))
	var outlaws := galaxy.factions.create("Outlaws", true)
	galaxy.factions.set_score(outlaws, shuttle.faction.top_faction, -30)
	var raider: Ship = Content.instantiate(&"b5:raider_fighter")
	raider.ship_id = galaxy.ids.next_ship()
	System.find_for(shuttle).add_ship(raider)
	raider.faction_id = outlaws.faction_id
	raider.place(Transform3D(Basis(), shuttle.global_position + Vector3(6000, 0, 0)))
	shuttle.detected_ships = [raider]
	var run := CargoRun.held_by(pilot, galaxy)
	CargoAlarm.look(pilot, galaxy, run)
	assert_true(CargoAlarm.is_running(run))
	var refuge := CargoRun.destination(galaxy, run)
	assert_eq(refuge, home)
	raider.free()
	var fund := _market(home).fund().balance
	var stock := _market(home).stock(FOOD)

	galaxy = _restart(galaxy, 2000)
	pilot = galaxy.zones.character_by_pilot_id(id)
	run = CargoRun.held_by(pilot, galaxy)
	home = _station(galaxy, "Ganymede")
	assert_true(CargoAlarm.is_running(run))
	assert_eq(CargoRun.destination(galaxy, run), home, "still to its shelter")
	assert_eq(run.params.step, CargoRun.Step.SELL)
	assert_eq(pilot.current_ship.cargo.units(FOOD), 50)
	assert_true(DockingPolicy.bring_aboard(home, pilot.current_ship))
	assert_true(_think(galaxy, id), "waits aboard")

	galaxy = _restart(galaxy, 3000)
	home = _station(galaxy, "Ganymede")
	run = CargoRun.held_by(galaxy.zones.character_by_pilot_id(id), galaxy)
	assert_true(_think(galaxy, id), "still waiting")
	assert_eq(CargoRun.craft_in(home, run).cargo.units[FOOD], 50)
	assert_eq([_market(home).fund().balance, _market(home).stock(FOOD)], [fund, stock])
	NetworkTime._tick = 3000 + CargoAlarm.CLEAR_TICKS
	assert_false(_think(galaxy, id), "clear: off again")
	assert_eq(CargoRun.destination(galaxy, run), _station(galaxy, "Callisto"))
