extends GutTest
## NPC freighters, slice 3 (#63): a CARGO_RUN between two star systems, through
## their gates and hyperspace. The rules, and what happens when a gate or a station
## is gone on the way. A whole flight is in test_cargo_run_systems_flight.gd.

const Ticks := preload("res://tests/unit/ticks.gd")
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
	galaxy.state.air_groups.tag(home.spawn_crew(Character.pilot_data("Fischer", ea.faction_id, 1, pilot_id)))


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
	return TreeRunner.of(preload("res://ai/trees/work_cargo_run.tres"), _pilot()).tick() == BT.SUCCESS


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
	ship.place(Transform3D(Basis(), BayApproach.to(other, other.global_position)[0]))
	assert_false(CargoRun.is_near(ship, other), "the same numbers, in another system's space")
	assert_true(CargoRun.is_near(_jump(ship, there, BayApproach.to(other, Vector3.ZERO)[0]), other))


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
	galaxy.factions.set_score(raiders, ea, -30)
	other.faction_id = raiders.faction_id
	assert_ne(CargoRun.destination(galaxy, run), other)
	assert_false(CargoRun.find_way_home(galaxy, run, there), "nowhere left")


func test_a_lost_or_hostile_station_in_another_system_turns_it_back() -> void:
	var run := _run()
	_think()
	var ship := _launch()
	assert_eq(CargoRun.trouble(ship, run, galaxy), "")
	var raiders := galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(raiders, ea, -30)
	other.faction_id = raiders.faction_id
	assert_ne(CargoRun.trouble(ship, run, galaxy), "", "hostile")
	other.leave()
	other.free()
	assert_ne(CargoRun.trouble(ship, run, galaxy), "", "gone")


# Choosing ---------------------------------------------------------------------------------

func test_a_trip_counts_each_leg() -> void:
	var trip := CommanderCargo.trip_seconds(home, other)
	assert_gt(trip, 2.0 * (50_000 + 50_000) / Steering.CRUISE_SPEED + 2.0 * 100_000 / hyperspace.speed_limit)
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


# Escorts go with it (#69) ----------------------------------------------------------------

func _escorted(threat_in := "Here") -> Array:
	ea.doctrine = FactionDoctrine.new()
	ea.doctrine.escort_fighters = 2
	ea.doctrine.intercept_range = 20_000.0
	var run := _run()
	_think()
	var ship := _launch()
	ship.place(Transform3D(Basis(), Vector3(0, 0, 20_000)))
	if threat_in:
		ea.system_threats.get_or_add(threat_in, {})[900] = {"seen": 0.0, "local": Vector3.ZERO}
	for i in 2:
		var id := galaxy.ids.next_pilot()
		galaxy.state.air_groups.add(home.ship_id, "Wing", id)
		galaxy.state.air_groups.tag(home.spawn_crew(Character.pilot_data("Lt %d" % id, ea.faction_id, 1, id)))
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = &"b5:aurora_starfury"
		_hangar(home).stored().append(r)
	return [run, ship]


func test_hostiles_where_the_shuttle_goes_count_too() -> void:
	_escorted("")
	assert_eq(CommanderEscort.send(galaxy, home), [] as Array[Objective], "none known on its way")
	ea.system_threats["Elsewhere"] = {900: {"seen": 0.0, "local": Vector3.ZERO}}
	assert_eq(CommanderEscort.send(galaxy, home), [] as Array[Objective], "not on its way")
	ea.system_threats["There"] = {901: {"seen": 0.0, "local": Vector3.ZERO}}
	assert_eq(CommanderEscort.send(galaxy, home).size(), 1)


func test_none_are_sent_to_a_shuttle_coming_home() -> void:
	var out := _escorted()
	CargoRun.turn_back(galaxy, out[0], "test")
	assert_eq(CommanderEscort.send(galaxy, home), [] as Array[Objective])


func test_the_escort_goes_on_in_every_system_until_the_shuttle_is_home() -> void:
	var out := _escorted()
	var ship: Ship = out[1]
	var order := CommanderEscort.send(galaxy, home)[0]
	assert_null(EscortDuty.system_to_reach(galaxy, order, home), "here")
	ship = _jump(ship, hyperspace)
	assert_false(EscortDuty.is_over(galaxy, order))
	assert_eq(EscortDuty.charge_of(galaxy, order), ship)
	assert_eq(EscortDuty.system_to_reach(galaxy, order, home), hyperspace)
	assert_true(EscortDuty.is_missing_escorts(galaxy, ship), "both are behind")
	assert_false(EscortDuty.charge_waits(galaxy, ship), "that is for beside their home")
	ship = _jump(ship, there)
	assert_false(EscortDuty.is_over(galaxy, order))
	assert_eq(EscortDuty.system_to_reach(galaxy, order, home), there)
	_dock(ship, other)
	assert_eq(EscortDuty.docked_at(galaxy, order), other)
	assert_eq(EscortDuty.system_to_reach(galaxy, order, home), there, "docked there")
	assert_false(EscortDuty.is_over(galaxy, order), "it comes back")


func test_an_escort_left_behind_fights_nobody_on_the_way() -> void:
	var out := _escorted()
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	fighter.faction_id = ea.faction_id
	here.add_ship(fighter)
	fighter.place(Transform3D(Basis(), Vector3(0, 0, 21_000)))
	var escort := fighter.spawn_crew(Character.pilot_data("Ives", ea.faction_id, 1, galaxy.ids.next_pilot()))
	assert_not_null(EscortDuty.post(galaxy, 0, home, out[1], [escort] as Array[Character]))
	var raiders := galaxy.factions.create("Raiders")
	galaxy.factions.set_score(raiders, ea, -30)
	var hostile: Ship = Content.instantiate(&"b5:aurora_starfury")
	hostile.ship_id = galaxy.ids.next_ship()
	hostile.faction_id = raiders.faction_id
	here.add_ship(hostile)
	hostile.place(Transform3D(Basis(), Vector3(0, 0, 22_000)))
	galaxy.fog.refresh()
	fighter.detected_ships.append(hostile)
	assert_eq(Engagement.nearest_hostile(escort), hostile, "near the charge")
	_jump(out[1], hyperspace, Vector3(0, 0, 21_500))
	assert_null(Engagement.nearest_hostile(escort), "the charge is in another system, whatever the numbers say")


func test_a_shuttle_lost_in_the_other_system_sends_its_escort_home_from_there() -> void:
	var out := _escorted()
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	fighter.faction_id = ea.faction_id
	there.add_ship(fighter)
	fighter.place(Transform3D(Basis(), Vector3(0, 0, 9200)))
	var id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(home.ship_id, "Wing", id)
	var escort := fighter.spawn_crew(Character.pilot_data("Ives", ea.faction_id, 1, id))
	galaxy.state.air_groups.tag(escort)
	var order := EscortDuty.post(galaxy, 0, home, out[1], [escort] as Array[Character])
	var ship := _jump(out[1], there)
	assert_false(EscortDuty.is_over(galaxy, order))
	assert_null(EscortDuty.system_to_reach(galaxy, order, fighter), "beside it")
	ship.free()
	assert_true(EscortDuty.is_over(galaxy, order))
	EscortDuty.finish(galaxy, order)
	assert_eq(order.state, Objective.State.CANCELLED)
	var travel := galaxy.state.objectives.all().filter(func(o: Objective) -> bool:
			return o.type == Objective.Type.TRAVEL and (id in o.claims or o.assignee_id == id))
	assert_eq(travel.size(), 1, "back through the gate")


## An escort out in [param where], with an order for the shuttle [param charge].
func _escort_in(where: System, charge: Ship) -> Character:
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	fighter.faction_id = ea.faction_id
	where.add_ship(fighter)
	fighter.place(Transform3D(Basis(), Vector3(0, 0, 9200)))
	var id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(home.ship_id, "Wing", id)
	var escort := fighter.spawn_crew(Character.pilot_data("Ives", ea.faction_id, 1, id))
	galaxy.state.air_groups.tag(escort)
	assert_true(ShipLaunch.helm_console(fighter).occupy(escort))
	assert_not_null(EscortDuty.post(galaxy, 0, home, charge, [escort] as Array[Character]))
	return escort


func _orders_of(pilot: int, type: Objective.Type) -> Array[Objective]:
	return galaxy.state.objectives.all().filter(func(o: Objective) -> bool:
			return o.type == type and (pilot in o.claims or o.assignee_id == pilot))


func test_with_their_home_gone_escorts_in_hyperspace_dock_in_another_system() -> void:
	var charge: Ship = _escorted()[1]
	var escort := _escort_in(hyperspace, charge)
	charge = _jump(charge, hyperspace)
	home.free()
	EscortDuty.finish(galaxy, EscortDuty.order_for(galaxy, charge.ship_id))
	var travel := _orders_of(escort.pilot_id, Objective.Type.TRAVEL)
	assert_eq(travel.size(), 1)
	assert_eq(travel[0].params.destination, "There")
	assert_eq(_orders_of(escort.pilot_id, Objective.Type.DOCK)[0].params.carrier_id, other.ship_id)


func test_an_escort_with_no_way_to_its_charge_goes_home() -> void:
	var charge: Ship = _escorted()[1]
	var escort := _escort_in(here, charge)
	charge = _jump(charge, there)
	var order := EscortDuty.order_for(galaxy, charge.ship_id)
	var runner := TreeRunner.of(preload("res://ai/trees/escort.tres"), escort)
	runner.tick()
	assert_has(order.claims, escort.pilot_id, "it can follow")
	_lose_gate(here)
	NetworkTime._tick += 60
	runner.tick()
	assert_does_not_have(order.claims, escort.pilot_id)
	assert_eq(_orders_of(escort.pilot_id, Objective.Type.DOCK).size(), 1, "home")


func test_an_escort_travelling_alone_is_left_to_thread_its_vortex() -> void:
	var charge: Ship = _escorted()[1]
	var escort := _escort_in(here, charge)
	_jump(charge, there)
	var drive := NpcTravel.gate_near(here, Vector3.ZERO).get_component(JumpDrive) as JumpDrive
	assert_true(drive.open(0))
	for i in 30:
		if drive.jump_point():
			break
		NetworkTime._tick = i * 20
		await Ticks.run(20, i * 20)
	escort.ai_pilot.thread_vortex(drive.jump_point())
	var task: BTAction = preload("res://ai/tasks/escort/follow_through_vortex.gd").new()
	var tree := BehaviorTree.new()
	tree.root_task = task
	TreeRunner.of(tree, escort).tick()
	assert_eq(escort.ai_pilot.threading(), drive.jump_point(), "not stopped")


func test_a_players_ship_heading_into_a_vortex_takes_its_escort_along() -> void:
	var gate := NpcTravel.gate_near(here, Vector3.ZERO)
	var drive := gate.get_component(JumpDrive) as JumpDrive
	assert_true(drive.open(0))
	for i in 30:
		if drive.jump_point():
			break
		NetworkTime._tick = i * 20
		await Ticks.run(20, i * 20)
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	ship.ship_id = galaxy.ids.next_ship()
	ship.faction_id = ea.faction_id
	here.add_ship(ship)
	var players: Players = galaxy.get_node("Players")
	players.register_player("Me", "", 1)
	var me := ship.spawn_crew(Character.pilot_data("Me", ea.faction_id, 1, galaxy.ids.next_pilot(),
			players.find_player_by_netid(1).player_id))
	assert_true(ShipLaunch.helm_console(ship).occupy(me))
	assert_eq(DockingPolicy.piloted_by(me), ship)
	var mouth := drive.jump_point().global_transform.orthonormalized()
	ship.place(Transform3D(mouth.basis, mouth * Vector3(0, 0, 1000)))
	assert_null(EscortDuty.vortex_of(ship), "it stays in front of it")
	ship.linear_velocity = mouth.basis * Vector3(0, 0, -200)
	assert_eq(EscortDuty.vortex_of(ship), drive.jump_point(), "5 s from going in")
	var vortex := drive.jump_point().get_component(JumpVortex) as JumpVortex
	vortex.direction = JumpVortex.Direction.EXIT
	assert_null(EscortDuty.vortex_of(ship), "an exit takes nobody in")
	vortex.direction = JumpVortex.Direction.ENTRY
	ship.linear_velocity = mouth.basis * Vector3(-300, 0, -50)
	assert_null(EscortDuty.vortex_of(ship), "past it")


func test_its_escorts_leave_the_shuttle_the_middle_before_the_gate() -> void:
	var out := _escorted()
	var ship: Ship = out[1]
	var axis := (NpcTravel.gate_near(here, Vector3.ZERO).get_node("VortexMouth") as Node3D).global_basis.z
	var middle := ship.global_position + Vector3(0, 0, 500)
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	fighter.faction_id = ea.faction_id
	here.add_ship(fighter)
	fighter.place(Transform3D(Basis(), middle))
	var escort := fighter.spawn_crew(Character.pilot_data("Ives", ea.faction_id, 1, galaxy.ids.next_pilot()))
	assert_ne(NpcTravel.free_spot(ship, middle, axis), middle, "somebody else's: beside it")
	EscortDuty.post(galaxy, 0, home, ship, [escort] as Array[Character])
	assert_eq(NpcTravel.free_spot(ship, middle, axis), middle)


func test_escorts_go_into_a_vortex_in_lanes_of_their_own() -> void:
	var gate := NpcTravel.gate_near(here, Vector3.ZERO)
	var drive := gate.get_component(JumpDrive) as JumpDrive
	assert_true(drive.open(0))
	for i in 30:  # The point comes once the gate has charged.
		if drive.jump_point():
			break
		NetworkTime._tick = i * 20
		await Ticks.run(20, i * 20)
	assert_not_null(drive.jump_point())
	var hazard := drive.jump_point().get_component(VortexHazard) as VortexHazard
	var lane := Vector2(250, 0)
	var at := Vector3(250, 0, 1500)
	var on_it := VortexEntry.wanted_velocity(hazard, at, Vector3.ZERO, 10.0, 20.0, true, lane)
	assert_almost_eq(on_it.x, 0.0, 0.01, "in its lane, not toward the axis")
	assert_lt(on_it.z, -100.0, "in")
	assert_lt(VortexEntry.wanted_velocity(hazard, at, Vector3.ZERO, 10.0, 20.0, true).x, 0.0, "alone: the axis")
	assert_almost_eq(VortexEntry.wanted_velocity(hazard, at, Vector3.ZERO, 10.0, 20.0, true, lane, 30.0).z, -30.0, 0.01,
			"no faster than the ship it goes in beside")
	assert_almost_eq(VortexEntry.wanted_velocity(hazard, at, Vector3.ZERO, 10.0, 20.0, true, lane, INF,
			Vector2(12, 0)).x, 12.0,
			0.01, "sliding along with it")
	assert_lt(VortexEntry.wanted_velocity(hazard, at, Vector3(40, 0, -100), 10.0, 20.0, true, lane, INF, Vector2(40, 0)).z,
			-100.0, "and that is no drift: in")
