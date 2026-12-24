extends GutTest
## NPC freighters, slice 3 (#63): a CARGO_RUN between two star systems, through
## their gates and hyperspace. The rules, and what happens when a gate or a station
## is gone on the way. A whole flight is in test_cargo_run_systems_flight.gd.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"

var galaxy: Galaxy
var here: System
var there: System
var hyperspace: System
var ea: Faction
var home: Ship
var other: Ship
var pilot_id := 0
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	here = _system("Here", Vector3.ZERO)
	there = _system("There", Vector3(60_000, 0, 80_000))
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	home = _station("Home", here, Vector3(0, 0, 50_000), 1000)
	other = _station("Other", there, Vector3(0, 0, 50_000), 200)
	home.keep_in_stock = {SHUTTLE: 3} as Dictionary[StringName, int]
	for i in 2:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = SHUTTLE
		_hangar(home).stored().append(r)
	pilot_id = galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(home.ship_id, "Cargo Flight", pilot_id)
	galaxy.state.air_groups.tag(home.spawn_crew(Character.pilot_data("Ens Fischer", ea.faction_id, 1, pilot_id)))


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _system(title: String, point: Vector3) -> System:
	var s: System = preload("res://systems/system_template.tscn").instantiate()
	s.name = title
	s.hyperspace_point = point
	galaxy.zones.add_system(s)
	var g: SpaceObject = Content.instantiate(&"b5:jump_gate")
	g.ship_id = galaxy.ids.next_ship()
	g.name = "Gate"
	s.add_object(g)
	return s


func _station(title: String, where: System, at: Vector3, stock: int) -> Ship:
	var s: Ship = Content.instantiate(&"b5:ea_trade_station")
	s.ship_id = galaxy.ids.next_ship()
	s.name = title
	where.add_station(s)
	s.place(Transform3D(Basis(), at))
	s.faction_id = ea.faction_id
	_market(s).open({WATER: 1000} as Dictionary[StringName, int], {WATER: stock} as Dictionary[StringName, int])
	galaxy.state.economy.ledger.mint(_market(s).fund(), 100_000, "test")
	return s


func _market(s: Ship) -> Market:
	return s.get_component(Market) as Market


func _hangar(s: Ship) -> ShipStorage:
	return s.get_component(ShipStorage) as ShipStorage


func _pilot() -> Character:
	return galaxy.zones.character_by_pilot_id(pilot_id)


func _run() -> Objective:
	var run := CargoRun.assign(galaxy, 0, home, _pilot(), home, other, WATER, 100)
	assert_not_null(run)
	assert_eq(TakeOrders.claim(_pilot(), galaxy), run, "taken")
	return run


func _think() -> bool:
	return CargoRun.work_aboard(_pilot(), galaxy, CargoRun.held_by(_pilot(), galaxy))


func _launch() -> Ship:
	assert_eq(CrewOrders.launch_for_orders(_pilot(), galaxy), "", "launched")
	var ship := _pilot().current_ship
	ship.is_spawning = false
	return ship


func _dock(ship: Ship, station: Ship) -> void:
	assert_true(DockingPolicy.bring_aboard(station, ship), "docked at " + station.name)
	ship.free()


## The jump: the same ship, as a new node in [param to].
func _jump(ship: Ship, to: System, at := Vector3(0, 0, 9000)) -> Ship:
	var moved := ZoneTransfer.move(ship, to, Transform3D(Basis(), at), Vector3.ZERO, Vector3.ZERO)
	ship.free()
	return moved


func _lose_gate(system: System) -> void:
	for o in system.get_objects():
		if o.name == "Gate":
			o.leave()
			o.free()


func _flying(ship: Ship) -> TreeRunner:
	return TreeRunner.of(preload("res://ai/trees/cargo_run.tres"), ship.get_crew()[0])


# A run ---------------------------------------------------------------------------

func test_a_whole_run_to_another_system_moves_goods_and_money_once() -> void:
	var run := _run()
	assert_true(_think(), "loads")
	var ship := _launch()
	assert_eq(CargoRun.destination(galaxy, run), other)
	assert_eq(CargoRun.trouble(ship, run, galaxy), "")
	ship = _jump(ship, hyperspace)
	assert_eq(CargoRun.held_by(_pilot(), galaxy), run, "a new character, the same order")
	assert_eq(ship.cargo.units(WATER), 100)
	assert_eq(CargoRun.trouble(ship, run, galaxy), "")
	ship = _jump(ship, there)
	assert_eq(CargoRun.trouble(ship, run, galaxy), "")
	_dock(ship, other)
	assert_true(_think(), "sells")
	assert_eq(run.params.sold, 100)
	assert_false(_think(), "off home")
	ship = _launch()
	assert_eq(_hangar(home).based_out(), [ship.ship_id] as Array[int], "its space is kept again")
	ship = _jump(_jump(ship, hyperspace), here)
	assert_eq(_hangar(home).based_out(), [ship.ship_id] as Array[int])
	_dock(ship, home)
	assert_true(_think())
	assert_eq(run.state, Objective.State.COMPLETED)
	assert_eq([_market(home).stock(WATER), _market(other).stock(WATER)], [900, 300])
	assert_eq(_market(home).fund().balance, 100_000 + int(run.params.earned))
	assert_eq(_market(other).fund().balance, 100_000 - int(run.params.earned))
	assert_eq(_hangar(home).stored().size(), 2)


func test_near_means_in_the_same_system() -> void:
	_run()
	_think()
	var ship := _launch()
	ship.place(Transform3D(Basis(), AiPilot.approach_to(other, other.global_position)[0]))
	assert_false(CargoRun.is_near(ship, other), "the same numbers, in another system's space")
	assert_true(CargoRun.is_near(_jump(ship, there, AiPilot.approach_to(other, Vector3.ZERO)[0]), other))


func test_an_order_from_before_it_named_both_systems_still_runs() -> void:
	var nearby := _station("Nearby", here, Vector3(0, 0, -50_000), 200)
	var run := CargoRun.assign(galaxy, 0, home, _pilot(), home, nearby, WATER, 100)
	run.params.erase("from_system")
	run.params.erase("to_system")
	assert_eq(CargoRun.destination(galaxy, run), home)
	run.params.step = CargoRun.Step.SELL
	assert_eq(CargoRun.destination(galaxy, run), nearby)


# Flying it: the travel tree, not a copy ---------------------------------------------

func test_bound_for_another_system_it_flies_to_the_gate() -> void:
	_run()
	_think()
	var ship := _launch()
	ship.place(Transform3D(Basis(), Vector3(0, 0, 20_000)))
	var tree := _flying(ship)
	for i in 5:
		tree.tick()
	var gate := NpcTravel.gate_for(ship, 0)
	var pilot := ship.get_crew()[0].ai_pilot
	assert_true(pilot.has_orders())
	assert_almost_eq(pilot.current_target(), NpcTravel.approach_point(gate), Vector3.ONE)


func test_in_hyperspace_it_follows_the_beam_there_and_back() -> void:
	var run := _run()
	_think()
	var ship := _jump(_launch(), hyperspace, Vector3(0, 0, 20_000))
	var tree := _flying(ship)
	for i in 5:
		tree.tick()
	var pilot := ship.get_crew()[0].ai_pilot
	assert_true(pilot.following_beam_to(there.hyperspace_point))
	CargoRun.turn_back(galaxy, run, "test")
	for i in 5:
		tree.tick()
	assert_true(pilot.following_beam_to(here.hyperspace_point), "turned round")


func test_a_leg_that_fails_never_sends_it_after_a_station_elsewhere() -> void:
	# The stations' places are in another system's space: it would fly off to nowhere.
	_run()
	_think()
	var ship := _launch()
	ship.place(Transform3D(Basis(), Vector3(0, 0, 20_000)))
	var tree := _flying(ship)
	for i in 5:
		tree.tick()
	_lose_gate(here)
	for i in 5:
		tree.tick()
		assert_eq(other.deck.place_in_queue(ship), 0)
	assert_eq(CargoRun.held_by(_pilot(), galaxy).params.step, CargoRun.Step.HOME)


# What goes wrong ----------------------------------------------------------------------

func test_no_gate_no_run() -> void:
	assert_eq(CargoRun.refusal(galaxy, home, _pilot(), home, other, WATER, 100), "")
	_lose_gate(there)
	assert_ne(CargoRun.refusal(galaxy, home, _pilot(), home, other, WATER, 100), "", "no way out there")


func test_the_way_there_lost_before_it_launches_puts_the_goods_back() -> void:
	var run := _run()
	assert_true(_think(), "loads")
	_lose_gate(here)
	assert_true(_think(), "turns back")
	assert_true(_think(), "unloads")
	assert_eq(run.state, Objective.State.CANCELLED)
	assert_eq(_market(home).stock(WATER), 1000)


func test_the_far_gate_lost_in_hyperspace_turns_it_home() -> void:
	var run := _run()
	_think()
	var ship := _jump(_launch(), hyperspace)
	_lose_gate(there)
	assert_ne(CargoRun.trouble(ship, run, galaxy), "", "no exit")
	CargoRun.turn_back(galaxy, run, "test")
	assert_true(CargoRun.find_way_home(galaxy, run, hyperspace))
	assert_eq(CargoRun.destination(galaxy, run), home)


func test_cut_off_from_home_it_docks_at_the_other_station_with_its_goods() -> void:
	var run := _run()
	_think()
	var ship := _jump(_jump(_launch(), hyperspace), there)
	_lose_gate(there)
	assert_eq(CargoRun.trouble(ship, run, galaxy), "", "it can still sell")
	CargoRun.turn_back(galaxy, run, "test")
	assert_true(CargoRun.find_way_home(galaxy, run, there))
	assert_eq(CargoRun.destination(galaxy, run), other, "no way home")
	_dock(ship, other)
	assert_true(_think())
	assert_eq(run.state, Objective.State.CANCELLED)
	assert_eq(_hangar(other).stored()[0].cargo.units[WATER], 100, "still aboard")
	assert_eq(_market(other).stock(WATER), 200)
	assert_eq(_pilot().current_ship, home, "a passenger home")


func test_cut_off_after_selling_there_the_money_still_counts() -> void:
	var run := _run()
	_think()
	_dock(_jump(_jump(_launch(), hyperspace), there), other)
	_lose_gate(there)
	assert_true(_think(), "sells")
	assert_true(_think(), "and stays: it doesn't launch for a home it can't reach")
	assert_eq(run.state, Objective.State.COMPLETED)
	assert_eq(_market(home).fund().balance, 100_000 + int(run.params.earned))
	assert_eq(_hangar(other).stored().size(), 1)


func test_both_gates_lost_in_hyperspace_ends_the_run_out_there() -> void:
	var run := _run()
	_think()
	var ship := _jump(_launch(), hyperspace, Vector3(0, 0, 20_000))
	_lose_gate(here)
	_lose_gate(there)
	var tree := _flying(ship)
	for i in 5:
		tree.tick()
	assert_eq(run.state, Objective.State.CANCELLED)
	assert_eq(ship.cargo.units(WATER), 100, "its cargo is still aboard")


func test_goods_that_could_not_be_brought_home_are_not_bought() -> void:
	var run := CargoRun.assign(galaxy, 0, home, _pilot(), other, home, WATER, 50, {"buy_limit": 1000})
	assert_not_null(run)
	TakeOrders.claim(_pilot(), galaxy)
	assert_false(_think(), "nothing to do at home but fetch its shuttle")
	var ship := _jump(_jump(_launch(), hyperspace), there)
	assert_eq(CargoRun.trouble(ship, run, galaxy), "")
	_lose_gate(here)
	assert_eq(CargoRun.trouble(ship, run, galaxy), "no way there")
	_dock(ship, other)
	var fund := _market(home).fund().balance
	for i in 3:
		_think()
	assert_eq(run.state, Objective.State.CANCELLED)
	assert_eq(_market(home).fund().balance, fund, "paid for nothing")
	assert_eq(_market(other).stock(WATER), 200)


func test_a_shelter_that_turns_hostile_is_given_up() -> void:
	var run := _run()
	_think()
	_jump(_jump(_launch(), hyperspace), there)
	_lose_gate(there)
	CargoRun.turn_back(galaxy, run, "test")
	assert_true(CargoRun.find_way_home(galaxy, run, there))
	assert_eq(CargoRun.destination(galaxy, run), other)
	var raiders := galaxy.factions.create("Raiders", true)
	raiders.relations[ea.faction_id] = -10
	other.faction_id = raiders.faction_id
	assert_ne(CargoRun.destination(galaxy, run), other)
	assert_false(CargoRun.find_way_home(galaxy, run, there), "nowhere left")


func test_a_lost_or_hostile_station_in_another_system_turns_it_back() -> void:
	var run := _run()
	_think()
	var ship := _launch()
	assert_eq(CargoRun.trouble(ship, run, galaxy), "")
	var raiders := galaxy.factions.create("Raiders", true)
	raiders.relations[ea.faction_id] = -10
	other.faction_id = raiders.faction_id
	assert_ne(CargoRun.trouble(ship, run, galaxy), "", "hostile")
	other.leave()
	other.free()
	assert_ne(CargoRun.trouble(ship, run, galaxy), "", "gone")


# Choosing ---------------------------------------------------------------------------------

func test_a_trip_counts_each_leg() -> void:
	var trip := CommanderCargo.trip_seconds(home, other)
	assert_gt(trip, 2.0 * (50_000 + 50_000) / AiPilot.CRUISE_SPEED + 2.0 * 100_000 / hyperspace.speed_limit)
	assert_lt(trip, CommanderCargo.MAX_TRIP)
	_lose_gate(there)
	assert_eq(CommanderCargo.trip_seconds(home, other), INF, "no way")


func test_its_commander_sends_a_run_to_another_system() -> void:
	var run := CommanderCargo.send_one(galaxy, 7, home)
	assert_not_null(run)
	assert_eq([run.params.from_id, run.params.to_id], [home.ship_id, other.ship_id])
	assert_eq([run.params.from_system, run.params.to_system], ["Here", "There"])


func test_a_station_weeks_from_the_far_gate_is_no_partner() -> void:
	other.place(Transform3D(Basis(), Vector3(0, 0, 4.0e8)))  # A Sandbox moon.
	assert_null(CommanderCargo.send_one(galaxy, 7, home))


func test_a_station_next_door_beats_one_in_another_system() -> void:
	var nearby := _station("Nearby", here, Vector3(0, 0, 70_000), 200)
	assert_eq(CommanderCargo.send_one(galaxy, 7, home).params.to_id, nearby.ship_id)


# Escorts stay in their system (#69 takes them through) ------------------------------------------

func _escorted() -> Array:
	ea.doctrine = FactionDoctrine.new()
	ea.doctrine.escort_fighters = 2
	var run := _run()
	_think()
	var ship := _launch()
	ship.place(Transform3D(Basis(), Vector3(0, 0, 20_000)))
	ea.system_threats.get_or_add("Here", {})[900] = {"seen": 0.0, "local": Vector3.ZERO}
	for i in 2:
		var id := galaxy.ids.next_pilot()
		galaxy.state.air_groups.add(home.ship_id, "Wing", id)
		galaxy.state.air_groups.tag(home.spawn_crew(Character.pilot_data("Lt %d" % id, ea.faction_id, 1, id)))
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = &"b5:aurora_starfury"
		_hangar(home).stored().append(r)
	return [run, ship]


func test_escorts_go_as_far_as_the_gate() -> void:
	var out := _escorted()
	var ship: Ship = out[1]
	var sent := CommanderEscort.send(galaxy, home)
	assert_eq(sent.size(), 1)
	assert_false(EscortDuty.is_over(galaxy, sent[0]))
	ship.place(Transform3D(Basis(), NpcTravel.approach_point(NpcTravel.gate_for(ship, 0)) + Vector3(0, 0, 3000)))
	assert_true(EscortDuty.is_over(galaxy, sent[0]), "before the vortex can take them too")
	EscortDuty.finish(galaxy, sent[0])
	assert_eq(sent[0].state, Objective.State.CANCELLED)


func test_none_are_sent_to_a_shuttle_already_at_the_gate_or_coming_home() -> void:
	var out := _escorted()
	var ship: Ship = out[1]
	ship.place(Transform3D(Basis(), NpcTravel.approach_point(NpcTravel.gate_for(ship, 0))))
	assert_eq(CommanderEscort.send(galaxy, home), [] as Array[Objective])
	CargoRun.turn_back(galaxy, out[0], "test")
	assert_false(CargoRun.leaves_by_gate(galaxy, ship), "home is here")
