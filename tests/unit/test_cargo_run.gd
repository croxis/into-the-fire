extends GutTest
## NPC freighters, slice 1 (#63): a CARGO_RUN order. A station's pilot takes one of
## its shuttles, buys (or loads) a good at one station, sells (or unloads) it at the other,
## and comes home. Its progress is plain data in the order, so a save keeps it.
## Here the shuttle is docked by hand; the flying is in test_cargo_run_flight.gd.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"
const FOOD := &"b5:foodstuffs"

var galaxy: Galaxy
var system: System
var ea: Faction
var home: Ship
var other: Ship
var pilot: Character
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	home = _station("Home", Vector3.ZERO, 1000)
	other = _station("Other", Vector3(0, 0, 50000), 200)
	_stock(home, 2)
	pilot = _crew(home, "Fischer")


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _station(station_name: String, at: Vector3, stock: int) -> Ship:
	var s: Ship = Content.instantiate(&"b5:ea_trade_station")
	s.ship_id = galaxy.ids.next_ship()
	s.name = station_name
	system.add_station(s)
	s.place(Transform3D(Basis(), at))
	s.faction_id = ea.faction_id
	_market(s).open({WATER: 1000} as Dictionary[StringName, int], {WATER: stock} as Dictionary[StringName, int])
	galaxy.state.economy.ledger.mint(_market(s).fund(), 100_000, "test")
	return s


## [param count] cargo shuttles in [param station]'s hangar, its own stock.
func _stock(station: Ship, count: int) -> void:
	for i in count:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = SHUTTLE
		_hangar(station).stored().append(r)


func _crew(station: Ship, who: String) -> Character:
	var id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(station.ship_id, "Cargo Flight", id)
	var c := station.spawn_crew(Character.pilot_data(who, ea.faction_id, 1, id))
	galaxy.state.air_groups.tag(c)
	return c


func _market(s: Ship) -> Market:
	return s.get_component(Market) as Market


func _hangar(s: Ship) -> ShipStorage:
	return s.get_component(ShipStorage) as ShipStorage


func _fund(s: Ship) -> int:
	return _market(s).fund().balance


## A run claimed by the pilot: 100 water, [param from] to [param to].
func _run(from := home, to := other, units := 100, limits := {}) -> Objective:
	var run := CargoRun.assign(galaxy, 0, home, pilot, from, to, WATER, units, limits)
	assert_not_null(run)
	assert_eq(TakeOrders.claim(pilot, galaxy), run, "taken")
	return run


## The pilot thinks once aboard (the crew tree's cargo branch).
func _think() -> bool:
	return TreeRunner.of(preload("res://ai/trees/work_cargo_run.tres"), _pilot()).tick() == BT.SUCCESS


## The pilot's character now: a new one each time it changes ships.
func _pilot() -> Character:
	return galaxy.zones.character_by_pilot_id(pilot_id())


var _pilot_id := 0
func pilot_id() -> int:
	if _pilot_id == 0:
		_pilot_id = pilot.pilot_id
	return _pilot_id


## The pilot launches in the run's shuttle; the ship.
func _launch() -> Ship:
	pilot_id()
	assert_eq(CrewOrders.launch_for_orders(_pilot(), galaxy), "", "launched")
	var ship := _pilot().current_ship
	assert_eq(CargoRun.trouble(ship, CrewOrders.held_claim(_pilot(), galaxy), galaxy), "", "not while launching")
	ship.is_spawning = false
	return ship


func _dock(ship: Ship, station: Ship) -> void:
	assert_true(DockingPolicy.bring_aboard(station, ship), "docked at " + station.name)
	ship.free()


func _water_everywhere() -> int:
	var n := _market(home).stock(WATER) + _market(other).stock(WATER)
	for s in system.get_ships():
		if s.is_queued_for_deletion():
			continue
		if s != home and s != other:
			n += s.cargo.units(WATER)
		for h in ShipStorage.all_of(s):
			for r in h.stored():
				n += r.cargo.units.get(WATER, 0) if r.cargo else 0
	return n


# The order --------------------------------------------------------------------

func test_order_types_keep_their_numbers() -> void:
	assert_eq(Objective.Type.CARGO_RUN, 20, "types are saved and sent as numbers")
	assert_eq(Objective.Type.ESCORT, 21, "new ones go at the end")


func test_an_impossible_run_is_refused() -> void:
	assert_eq(CargoRun.refusal(galaxy, home, pilot, home, other, WATER, 100), "")
	assert_ne(CargoRun.refusal(galaxy, home, pilot, home, home, WATER, 100), "", "nowhere to go")
	assert_ne(CargoRun.refusal(galaxy, home, pilot, home, other, WATER, 0), "", "nothing to carry")
	assert_ne(CargoRun.refusal(galaxy, home, pilot, home, other, FOOD, 10), "", "not traded there")
	var third := _station("Third", Vector3(50000, 0, 0), 500)
	assert_ne(CargoRun.refusal(galaxy, home, pilot, other, third, WATER, 10), "", "home is at one end")
	_run()
	assert_ne(CargoRun.refusal(galaxy, home, pilot, home, other, WATER, 100), "", "busy")
	_hangar(home).stored().clear()
	assert_ne(CargoRun.refusal(galaxy, home, _crew(home, "Mensah"), home, other, WATER, 100), "", "no shuttle")


func test_a_free_pilot_is_one_of_the_stations_own_with_nothing_to_do() -> void:
	assert_eq(CargoRun.free_pilot(galaxy, home), pilot)
	_run()
	assert_null(CargoRun.free_pilot(galaxy, home))


func test_a_player_never_takes_one() -> void:
	var run := CargoRun.assign(galaxy, 0, home, pilot, home, other, WATER, 100)
	pilot._player_pilot_id = 7
	assert_false(CrewOrders.can_do(pilot, run))


func test_the_host_command_sends_a_free_pilot() -> void:
	var commands := CargoCommands.new(galaxy)
	assert_false(commands.npc_cargo("Nowhere", "Other", "water", 100))
	assert_false(commands.npc_cargo("Home", "Other", "foodstuffs", 100), "not traded")
	assert_false(commands.npc_cargo("Home", "Other", "water", 100, "back"), "a word it doesn't know")
	assert_true(galaxy.state.objectives.assigned_to(pilot.pilot_id).is_empty())
	assert_true(commands.npc_cargo("home", "other", "water", 100, "fetch"))
	var run: Objective = galaxy.state.objectives.assigned_to(pilot.pilot_id)[0]
	assert_eq([run.type, run.params.from_id, run.params.to_id, run.params.units],
			[Objective.Type.CARGO_RUN, other.ship_id, home.ship_id, 100])
	assert_false(commands.npc_cargo("Home", "Other", "water", 100), "its only pilot is busy")


# Whole runs -------------------------------------------------------------------

func test_a_run_from_home_sells_at_the_other_station() -> void:
	var run := _run()
	assert_true(_think(), "loads")
	assert_eq(_market(home).stock(WATER), 900)
	assert_eq(_fund(home), 100_000, "its own goods cost it nothing")
	assert_false(_think(), "then there is nothing to do here but launch")
	var ship := _launch()
	assert_eq(ship.cargo.units(WATER), 100)
	assert_eq(CargoRun.destination(galaxy, run), other)
	var price := _market(other).quote_sell(WATER, 100)
	_dock(ship, other)
	assert_true(_think(), "sells")
	assert_eq(_fund(home), 100_000 + price, "the station's fund earns")
	assert_eq(_market(other).stock(WATER), 300)
	assert_eq(galaxy.state.economy.wallet_of(_pilot()).balance, 0, "not the pilot")
	assert_false(_think())
	ship = _launch()
	assert_eq(CargoRun.destination(galaxy, run), home)
	_dock(ship, home)
	assert_true(_think(), "done")
	assert_eq(run.state, Objective.State.COMPLETED)
	assert_eq(run.params.earned, price)
	assert_eq(run.params.sold, 100)
	assert_eq(_hangar(home).stored().size(), 2, "both shuttles home")


func test_a_fetching_run_buys_there_and_unloads_at_home() -> void:
	var run := _run(other, home)
	assert_false(_think(), "off empty")
	var ship := _launch()
	assert_eq(CargoRun.destination(galaxy, run), other)
	_dock(ship, other)
	var price := _market(other).quote_buy(WATER, 100)
	assert_true(_think(), "buys")
	assert_eq(_fund(home), 100_000 - price)
	ship = _launch()
	_dock(ship, home)
	assert_true(_think(), "unloads")
	assert_true(_think(), "done")
	assert_eq(run.state, Objective.State.COMPLETED)
	assert_eq(_market(home).stock(WATER), 1100, "over its target: they are its own goods")
	assert_eq(run.params.spent, price)
	assert_eq(_water_everywhere(), 1200)


# When it goes wrong -----------------------------------------------------------

func test_what_does_not_sell_comes_home() -> void:
	var run := _run()
	_think()
	var ship := _launch()
	_market(other).hold.add(WATER, 760)  # Others filled it: it wants 40 more.
	_dock(ship, other)
	assert_true(_think())
	assert_eq(run.params.sold, 40)
	ship = _launch()
	assert_eq(ship.cargo.units(WATER), 60)
	_dock(ship, home)
	assert_true(_think())
	assert_eq(run.state, Objective.State.COMPLETED)
	assert_eq(_market(home).stock(WATER), 960, "the rest is back in store")


func test_a_price_that_got_worse_sells_nothing() -> void:
	var run := _run(home, other, 100, {"sell_floor": 1_000_000})
	_think()
	_dock(_launch(), other)
	assert_true(_think())
	assert_eq(_market(other).stock(WATER), 200)
	_dock(_launch(), home)
	_think()
	assert_eq(run.state, Objective.State.CANCELLED, "it came to nothing")
	assert_eq(_market(home).stock(WATER), 1000)
	assert_eq(_fund(home), 100_000)


func test_nothing_to_buy_sends_it_home_empty() -> void:
	var run := _run(other, home)
	_think()  # Picks its shuttle.
	var ship := _launch()
	_market(other).hold.remove(WATER, 200)
	_dock(ship, other)
	assert_true(_think())
	assert_eq(CargoRun.destination(galaxy, run), home)
	_dock(_launch(), home)
	_think()
	assert_eq(run.state, Objective.State.CANCELLED)


func test_a_short_fund_buys_what_it_can() -> void:
	_run(other, home)
	_think()  # Picks its shuttle.
	var ship := _launch()
	var budget := _market(other).quote_buy(WATER, 30)
	var fund := _market(home).fund()
	galaxy.state.economy.ledger.sink(fund, fund.balance - budget, "test")
	_dock(ship, other)
	assert_true(_think())
	assert_eq(_fund(home), 0)
	assert_eq(_market(other).stock(WATER), 170)
	assert_eq(_water_everywhere(), 1200)


func test_nothing_to_load_at_home_ends_it_at_once() -> void:
	_market(home).hold.remove(WATER, 1000)
	var run := CargoRun.assign(galaxy, 0, home, pilot, home, other, WATER, 100)
	TakeOrders.claim(pilot, galaxy)
	_think()
	_think()
	assert_eq(run.state, Objective.State.CANCELLED)
	assert_null(CrewOrders.held_claim(pilot, galaxy))


func test_a_part_full_hold_takes_what_fits() -> void:
	for r in _hangar(home).stored():
		r.cargo = ObjectRecord.Cargo.new()
		r.cargo.units[FOOD] = 1
	var free := StoredHold.hold_of(_hangar(home).stored()[0])
	var fits := free.units_that_fit(WATER)
	free.free()
	_market(home).hold.add(WATER, 1000)
	_run(home, other, 1000)
	assert_true(_think())
	assert_eq(_market(home).stock(WATER), 2000 - fits)
	assert_eq(_water_everywhere(), 2200)


func test_a_lost_destination_turns_it_back() -> void:
	var run := _run()
	_think()
	var ship := _launch()
	other.leave()
	other.free()
	assert_ne(CargoRun.trouble(ship, run, galaxy), "")
	CargoRun.turn_back(galaxy, run, "its station is gone")
	assert_eq(CargoRun.destination(galaxy, run), home)
	_dock(ship, home)
	_think()
	assert_eq(run.state, Objective.State.CANCELLED)
	assert_eq(_market(home).stock(WATER), 1000)


func test_a_hostile_destination_turns_it_back() -> void:
	var run := _run()
	_think()
	var ship := _launch()
	assert_eq(CargoRun.trouble(ship, run, galaxy), "")
	var raiders := galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(raiders, ea, -30)
	other.faction_id = raiders.faction_id
	assert_ne(CargoRun.trouble(ship, run, galaxy), "")


func test_a_full_hangar_is_worth_waiting_for() -> void:
	var run := _run()
	_think()
	var ship := _launch()
	_hangar(other).capacity = 0
	assert_eq(DockingPolicy.request_refusal(other, ship), "hangar full")
	assert_eq(CargoRun.trouble(ship, run, galaxy), "", "not a reason to give up yet")


func test_a_lost_home_leaves_the_cargo_in_the_shuttle_at_the_other_station() -> void:
	var run := _run()
	_think()
	var ship := _launch()
	home.leave()
	home.free()
	assert_ne(CargoRun.trouble(ship, run, galaxy), "", "nobody to trade for")
	CargoRun.turn_back(galaxy, run, "its home is gone")
	assert_eq(CargoRun.destination(galaxy, run), other)
	_dock(ship, other)
	assert_true(_think())
	assert_eq(run.state, Objective.State.CANCELLED)
	assert_eq(_market(other).stock(WATER), 200, "nothing sold")
	assert_eq(_hangar(other).stored()[0].cargo.units[WATER], 100)


func test_a_destroyed_shuttle_ends_the_run() -> void:
	var run := _run()
	_think()
	var ship := _launch()
	ship.health = 0
	assert_eq(run.state, Objective.State.CANCELLED)
	assert_eq(_market(other).stock(WATER), 200)
	assert_eq(_fund(home), 100_000)


func test_a_shuttle_someone_took_ends_the_run() -> void:
	var run := _run()
	_think()
	var record := CargoRun.craft_in(home, run)
	_hangar(home).take(record)
	assert_true(_think())
	assert_eq(run.state, Objective.State.CANCELLED)


func test_two_runs_take_two_shuttles() -> void:
	var first := _run()
	_think()
	var second_pilot := _crew(home, "Mensah")
	var second := CargoRun.assign(galaxy, 0, home, second_pilot, home, other, WATER, 50)
	TakeOrders.claim(second_pilot, galaxy)
	TreeRunner.of(preload("res://ai/trees/work_cargo_run.tres"), second_pilot).tick()
	assert_ne(first.params.craft_id, second.params.craft_id)
	assert_ne(second.params.craft_id, 0)


func test_a_ship_that_is_not_the_stations_is_never_taken() -> void:
	for r in _hangar(home).stored():
		r.object_id = galaxy.ids.next_ship()
		r.ownership = ShipOwnership.for_faction(ea.faction_id)  # The side's, not based here: a visitor.
	assert_ne(CargoRun.refusal(galaxy, home, pilot, home, other, WATER, 10), "")


func test_it_does_not_pick_fights() -> void:
	_run()
	assert_true(Engagement.going_home(pilot, galaxy))


func test_only_the_bay_it_left_holds_it_to_a_straight_course() -> void:
	var run := _run()
	_think()
	var ship := _launch()
	var bay := DockingPolicy.bays_of(home)[0]
	ship.place(bay.global_transform)
	assert_eq(CargoRun.bay_around(ship, other).get("station"), home)
	assert_true(CargoRun.bay_around(ship, home).is_empty(), "going in is not leaving")
	ship.place(Transform3D(Basis(), bay.global_position + Vector3(0, 0, -CargoRun.LEFT_BAY - 10)))
	assert_true(CargoRun.bay_around(ship, other).is_empty(), "clear")
	assert_eq(run.params.step, CargoRun.Step.SELL)


func test_near_is_near_the_bay_not_the_stations_middle() -> void:
	# Babylon 5's bay is 3.9 km from its middle: a shuttle waiting beside it was never "near".
	var b5: Ship = Content.instantiate(&"b5:babylon_5")
	b5.ship_id = galaxy.ids.next_ship()
	system.add_station(b5)
	b5.place(Transform3D(Basis(), Vector3(0, 0, -200000)))
	_run()
	_think()
	var ship := _launch()
	var way := BayApproach.to(b5, b5.global_position)
	ship.place(Transform3D(Basis(), way[0] + Vector3(0, 250, 0)))
	assert_gt(ship.global_position.distance_to(b5.global_position), CargoRun.NEAR)
	assert_true(CargoRun.is_near(ship, b5))
	ship.place(Transform3D(Basis(), way[1]))
	assert_eq(CargoRun.bay_around(ship, other).get("station"), b5, "in its bay")


func test_with_no_room_it_waits_outside_without_asking_for_the_bay() -> void:
	# In the only bay with the hangar full, it would keep every launch in, so no room would ever come.
	_run()
	_think()
	var ship := _launch()
	var way := BayApproach.to(other, other.global_position)
	ship.place(Transform3D(Basis(), way[0] + Vector3(0, 0, -1000)))
	_hangar(other).capacity = 0
	assert_true(FlyOrders.fly(_pilot()))
	assert_null(other.deck.cleared_lane(ship), "not cleared")
	assert_eq(other.deck.place_in_queue(ship), 0, "nor waiting for it")
	assert_true(_pilot().ai_pilot.has_orders(), "holding beside it")
	_hangar(other).capacity = 20
	assert_true(FlyOrders.fly(_pilot()))
	assert_not_null(other.deck.cleared_lane(ship), "room: in it goes")


func test_a_run_that_ends_aboard_takes_back_its_wait_to_launch() -> void:
	var run := _run()
	_think()
	assert_true(home.deck.queue_launch(pilot, run.params.craft_id))
	other.leave()
	other.free()
	assert_true(_think(), "turns back")
	assert_eq(home.deck.launches_waiting(), 0, "or it would launch with no orders")


# A whole thought ----------------------------------------------------------------

## One thought of the pilot aboard, by the whole crew tree (ai/roles/crew.tres): past its 1 s wait.
func _whole_thought() -> void:
	TreeRunner.of(load("res://ai/roles/crew.tres"), _pilot()).tick(2, 1.1)


func test_it_loads_in_one_thought_and_launches_in_the_next() -> void:
	var run := _run()
	pilot_id()
	_whole_thought()
	assert_eq(_pilot().current_ship, home)
	assert_eq(run.params.step, CargoRun.Step.SELL)
	_whole_thought()
	assert_eq(_pilot().current_ship.ship_id, run.params.craft_id, "nothing more to do here")


func test_a_pilot_left_without_a_shuttle_waits_for_no_launch() -> void:
	var run := _run()
	_think()
	_dock(_launch(), other)
	var there := _pilot()
	assert_true(other.deck.queue_launch(there, run.params.craft_id))
	_hangar(other).take(CargoRun.craft_in(other, run))
	assert_true(_think())
	assert_eq(run.state, Objective.State.CANCELLED)
	assert_ne(there.current_ship, other, "home as a passenger")
	assert_eq(_pilot().current_ship, home)
	assert_eq(other.deck.launches_waiting(), 0)
	assert_eq(other.deck.launch_craft(there), 0)


func test_with_home_and_shuttle_both_gone_one_thought_ends_it() -> void:
	var run := _run()
	_think()
	_dock(_launch(), other)
	home.leave()
	home.free()
	_hangar(other).take(CargoRun.craft_in(other, run))
	assert_true(_think())
	assert_eq(run.params.step, CargoRun.Step.HOME, "turned back first")
	assert_eq(run.state, Objective.State.CANCELLED)
	assert_eq(_pilot().current_ship, other, "nowhere to go")


func test_home_gone_after_it_docked_one_thought_leaves_the_goods_there() -> void:
	var run := _run()
	_think()
	_dock(_launch(), other)
	home.leave()
	home.free()
	assert_true(_think())
	assert_eq(run.state, Objective.State.CANCELLED)
	assert_eq(_market(other).stock(WATER), 200, "nobody to sell them for")


func test_the_shuttle_it_was_to_load_taken_it_picks_the_other() -> void:
	var run := _run()
	assert_eq(run.params.craft_id, 0)
	galaxy.state.objectives.set_params(run.id, {"craft_id": 9999})  # Picked, then taken before it loaded.
	assert_true(_think())
	assert_ne(int(run.params.craft_id), 9999)
	assert_eq(run.params.step, CargoRun.Step.SELL)


func test_with_nothing_to_do_here_it_does_nothing() -> void:
	var run := _run()
	_think()
	assert_true(home.deck.queue_launch(pilot, run.params.craft_id))
	var before := run.params.duplicate(true)
	assert_false(_think())
	assert_eq(run.params, before)
	assert_eq(home.deck.launches_waiting(), 1, "it still waits to launch")


# Saves ------------------------------------------------------------------------

func test_a_save_keeps_a_run_as_it_stands() -> void:
	var run := _run(home, other, 100, {"sell_floor": 3})
	_think()
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	var statements: Array = WorldSave.SCHEMA.map(func(sql: String) -> Array: return [sql])
	WorldSave._objective_rows(run, statements)
	assert_eq(store.transaction(statements), OK)
	var back := WorldSave._load_objectives(store)
	assert_eq(back.size(), 1)
	if back.size() == 1:
		assert_eq(back[0].type, Objective.Type.CARGO_RUN)
		assert_eq(back[0].claims, run.claims)
		assert_eq_deep(back[0].params, run.params)
	store.close()


func test_a_shuttle_out_when_war_comes_turns_back_and_sells_nothing_there() -> void:
	# #122: the other station's side becomes an enemy with the shuttle under way, or in its hangar.
	var narn := galaxy.factions.create("Narn Regime", true)
	other.faction_id = narn.faction_id
	var run := _run()
	_think()
	var ship := _launch()
	assert_eq(CargoRun.trouble(ship, run, galaxy), "")
	assert_eq(FactionScores.change_to(galaxy, ea, narn, -30), "")
	assert_ne(CargoRun.trouble(ship, run, galaxy), "")
	CargoRun.turn_back(galaxy, run, "war")
	assert_eq(CargoRun.next_station(galaxy, run), home)
	assert_eq(FactionScores.change_to(galaxy, ea, narn, 0), "")
	assert_eq(CargoRun.refusal(galaxy, home, null, home, other, WATER, 1), "no pilot of the station's own aboard",
			"peace: the other station is no reason not to go")


func test_a_home_that_became_an_enemy_is_no_place_to_end() -> void:
	# A company's ship based there (#122): its station would never let it in.
	var narn := galaxy.factions.create("Narn Regime", true)
	var run := _run()
	galaxy.state.objectives.set_params(run.id, {"step": CargoRun.Step.HOME})
	home.faction_id = narn.faction_id
	assert_eq(CargoRun.next_station(galaxy, run), home)
	FactionScores.change_to(galaxy, ea, narn, -30)
	assert_eq(CargoRun.next_station(galaxy, run), other)
