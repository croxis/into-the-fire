extends GutTest
## A threatened NPC cargo shuttle runs, then goes on with its run (#75; owner,
## 2026-12-25): in a star system from any armed hostile its side sees within 10 km, to
## the nearest station or warship of its side; in hyperspace only once hit, past the gate.
## Flown for real in test_cargo_alarm_flight.gd; saved in test_cargo_run_save.gd.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"
const RAIDER := &"b5:raider_fighter"
## A warship with bays a shuttle fits: a Hyperion's are too small.
const BIG_BAYS := &"b5:raider_carrier"
const STARFURY := &"b5:aurora_starfury"
const TREE := preload("res://ai/trees/cargo_run.tres")

var galaxy: Galaxy
var here: System
var there: System
var hyperspace: System
var ea: Faction
var raiders: Faction
var home: Ship
var other: Ship
var pilot_id := 0
var run: Objective
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = 1000
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	raiders = galaxy.factions.create("Raiders", true)
	raiders.relations[ea.faction_id] = -10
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


func _work() -> bool:
	return TreeRunner.of(preload("res://ai/trees/work_cargo_run.tres"), _pilot()).tick() == BT.SUCCESS


func _launch() -> Ship:
	assert_eq(CrewOrders.launch_for_orders(_pilot(), galaxy), "", "launched")
	var ship := _pilot().current_ship
	ship.is_spawning = false
	return ship


## The loaded shuttle, out flying from home to other, [param at] in [param where].
func _shuttle(where: System = null, at := Vector3(0, 0, 20_000)) -> Ship:
	run = CargoRun.assign(galaxy, 0, home, _pilot(), home, other, WATER, 100)
	assert_eq(TakeOrders.claim(_pilot(), galaxy), run)
	assert_true(_work(), "loads")
	var ship := _launch()
	if where and where != here:
		var moved := ZoneTransfer.move(ship, where, Transform3D(Basis(), at), Vector3.ZERO, Vector3.ZERO)
		ship.free()
		return moved
	ship.place(Transform3D(Basis(), at))
	return ship


func _dock(ship: Ship, station: Ship) -> void:
	assert_true(DockingPolicy.bring_aboard(station, ship), "docked at " + station.name)
	ship.free()


## A ship of [param side], [param away] from [param near]; one of the Raiders' is seen by it.
func _ship(content_id: StringName, side: Faction, near: Ship, away: Vector3) -> Ship:
	var s: Ship = Content.instantiate(content_id)
	s.ship_id = galaxy.ids.next_ship()
	s.name = "%s %d" % [side.resource_name, s.ship_id]
	System.find_for(near).add_ship(s)
	s.faction_id = side.faction_id
	s.place(Transform3D(Basis(), near.global_position + away))
	if side == raiders:
		near.detected_ships.append(s)
	return s


## Takes [param ship] out of the world, and out of its watchers' sensors.
func _gone(ship: Ship) -> void:
	for system in galaxy.zones.systems():
		for s in system.get_ships():
			s.detected_ships.erase(ship)
	ship.free()


func _look(hit := false) -> bool:
	CargoAlarm.look(_pilot(), galaxy, run, hit)
	return CargoAlarm.is_running(run)


func _wait(ticks: int) -> void:
	NetworkTime._tick += ticks


func _fly_player(ship: Ship, who: String) -> Character:
	var players: Players = galaxy.get_node("Players")
	players.check_player(who, "pw", multiplayer.get_unique_id())
	var c := ship.spawn_crew(Character.pilot_data(who, ea.faction_id, multiplayer.get_unique_id(),
			galaxy.ids.next_pilot(), (players.get_node(who) as Player).player_id, 0))
	if c.current_console == null:
		ShipLaunch.helm_console(ship).occupy(c)
	return c


# What a threat is ---------------------------------------------------------------

func test_an_armed_hostile_within_10_km_makes_it_run_to_the_nearest_shelter() -> void:
	var ship := _shuttle()
	assert_false(_look(), "nobody there")
	var raider := _ship(RAIDER, raiders, ship, Vector3(10_500, 0, 0))
	assert_false(_look(), "too far off")
	raider.place(Transform3D(Basis(), ship.global_position + Vector3(9500, 0, 0)))
	assert_true(_look())
	assert_eq(CargoRun.destination(galaxy, run), home, "the nearest")
	assert_eq(CargoRun.next_station(galaxy, run), other, "its run goes on afterwards")
	assert_eq(run.params.step, CargoRun.Step.SELL)


func test_one_its_side_does_not_see_is_no_threat() -> void:
	var ship := _shuttle()
	_ship(RAIDER, raiders, ship, Vector3(5000, 0, 0))
	ship.detected_ships.clear()
	assert_false(_look())


func test_unarmed_and_neutral_ships_are_no_threat() -> void:
	var ship := _shuttle()
	_ship(SHUTTLE, raiders, ship, Vector3(3000, 0, 0))
	var drazi := galaxy.factions.create("Drazi", true)
	ship.detected_ships.append(_ship(RAIDER, drazi, ship, Vector3(3000, 500, 0)))
	assert_false(_look())


func test_a_hacked_transponder_fools_it_until_the_cover_is_blown() -> void:
	var ship := _shuttle()
	var raider := _ship(RAIDER, raiders, ship, Vector3(3000, 0, 0))
	raider.shown_faction_id = ea.faction_id
	assert_false(_look())
	raider.shown_faction_id = raiders.faction_id
	assert_true(_look())


func test_a_warship_nearer_than_any_station_is_the_shelter() -> void:
	var ship := _shuttle()
	var warship := _ship(BIG_BAYS, ea, ship, Vector3(0, 0, -9000))
	_ship(&"b5:hyperion", raiders, ship, Vector3(0, 9000, 0))  # Hostile: a threat, no shelter.
	assert_true(_look())
	assert_eq(CargoRun.destination(galaxy, run), warship)
	_gone(warship)
	assert_false(_look(), "gone")
	assert_true(_look())
	assert_eq(CargoRun.destination(galaxy, run), home)


func test_a_warship_whose_bays_are_too_small_is_no_shelter() -> void:
	var ship := _shuttle()
	_ship(&"b5:hyperion", ea, ship, Vector3(0, 0, -9000))
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	assert_true(_look())
	assert_eq(CargoRun.destination(galaxy, run), home, "it would jam in the Hyperion's")


# Escorts --------------------------------------------------------------------------

func test_it_trusts_an_escort_near_it_and_runs_without() -> void:
	var ship := _shuttle()
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	var npc := home.spawn_crew(Character.pilot_data("Lt Keffer", ea.faction_id, 1, galaxy.ids.next_pilot()))
	assert_not_null(EscortDuty.post(galaxy, 0, home, ship, [npc] as Array[Character]))
	var fury := _ship(STARFURY, ea, ship, Vector3(0, 6000, 0))
	fury.spawn_crew(npc.serialize())
	npc.free()
	assert_true(_look(), "it is too far off to help")
	fury.place(Transform3D(Basis(), ship.global_position + Vector3(0, 1000, 0)))
	assert_false(_look(), "with it again")


func test_a_patrol_passing_by_is_no_escort() -> void:
	var ship := _shuttle()
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	_ship(STARFURY, ea, ship, Vector3(0, 1000, 0)).spawn_crew(
			Character.pilot_data("Lt Keffer", ea.faction_id, 1, galaxy.ids.next_pilot()))
	assert_true(_look())


func test_it_trusts_a_players_fighter_of_its_side_but_not_an_unarmed_craft() -> void:
	var ship := _shuttle()
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	_fly_player(_ship(SHUTTLE, ea, ship, Vector3(0, -1000, 0)), "Ann")
	assert_true(_look())
	_gone(galaxy.zones.systems().filter(func(s: System) -> bool: return s == here)[0].get_ships().back())
	_fly_player(_ship(STARFURY, ea, ship, Vector3(0, 1000, 0)), "Ann")
	assert_false(_look())


func test_running_it_does_not_stop_for_escorts_still_on_their_way() -> void:
	var ship := _shuttle(null, BayApproach.to(home, Vector3.ZERO)[0] + Vector3(0, 0, -5000))
	var npc := home.spawn_crew(Character.pilot_data("Lt Keffer", ea.faction_id, 1, galaxy.ids.next_pilot()))
	assert_not_null(EscortDuty.post(galaxy, 0, home, ship, [npc] as Array[Character]))
	assert_true(EscortDuty.charge_waits(galaxy, ship))
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	var tree := TreeRunner.of(TREE, _pilot())
	for i in 3:
		tree.tick()
		_wait(30)
	assert_true(CargoAlarm.is_running(run))
	assert_almost_eq(_pilot().ai_pilot.current_target(), BayApproach.to(home, ship.global_position)[0],
			Vector3.ONE * 300.0)
	assert_true(_pilot().ai_pilot.hurries)


func test_sheltering_at_home_does_not_end_its_escort() -> void:
	var ship := _shuttle()
	var npc := home.spawn_crew(Character.pilot_data("Lt Keffer", ea.faction_id, 1, galaxy.ids.next_pilot()))
	var order := EscortDuty.post(galaxy, 0, home, ship, [npc] as Array[Character])
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	assert_true(_look())
	_dock(ship, home)
	assert_false(EscortDuty.is_over(galaxy, order))
	galaxy.state.objectives.set_params(run.id, {"step": CargoRun.Step.HOME})
	assert_true(EscortDuty.is_over(galaxy, order), "home for good")


# Its end ----------------------------------------------------------------------------

func test_it_goes_on_a_minute_after_the_last_threat() -> void:
	var ship := _shuttle()
	var raider := _ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	assert_true(_look())
	_wait(CargoAlarm.CLEAR_TICKS)
	assert_true(_look(), "still there")
	_gone(raider)
	_wait(CargoAlarm.CLEAR_TICKS - 1)
	assert_true(_look())
	_wait(1)
	assert_false(_look())
	assert_eq(CargoRun.destination(galaxy, run), other)


func test_a_threat_that_never_goes_holds_it_ten_minutes_and_no_more() -> void:
	var ship := _shuttle()
	var raider := _ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	assert_true(_look())
	_wait(CargoAlarm.LONGEST_TICKS - 1)
	assert_true(_look())
	_wait(1)
	assert_false(_look())
	_wait(30)
	assert_false(_look(), "it goes on although they are there")
	_gone(raider)
	_wait(CargoAlarm.LONGEST_TICKS)
	assert_false(_look())
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	assert_true(_look(), "another one, later, is a new threat")


func test_a_raider_waiting_on_its_way_does_not_turn_it_back_for_good() -> void:
	# It ran out of their sight, went on after a minute, met them again, ran...
	var ship := _shuttle()
	var raider := _ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	var ran := 0
	for i in 20:
		raider.place(Transform3D(Basis(), ship.global_position + Vector3(6000, 0, 0)))
		if not _look():
			break
		ran += 1
		raider.place(Transform3D(Basis(), ship.global_position + Vector3(20_000, 0, 0)))
		_wait(CargoAlarm.CLEAR_TICKS)
		assert_false(_look(), "clear")
	assert_eq(ran, 10, "ten minutes in all")


# Goods and money -----------------------------------------------------------------------

func test_it_shelters_aboard_then_delivers_with_goods_and_money_whole() -> void:
	var ship := _shuttle()
	var raider := _ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	assert_true(_look())
	assert_eq(CargoRun.trouble(ship, run, galaxy), "")
	_dock(ship, home)
	raider.place(Transform3D(Basis(), home.global_position + Vector3(9000, 0, 0)))
	home.detected_ships.append(raider)
	assert_true(_work(), "stays in")
	assert_eq(run.params.step, CargoRun.Step.SELL)
	assert_eq(CargoRun.craft_in(home, run).cargo.units[WATER], 100, "the goods stay in the shuttle")
	assert_eq([_market(home).stock(WATER), _market(home).fund().balance], [900, 100_000])
	_gone(raider)
	_wait(CargoAlarm.CLEAR_TICKS)
	assert_false(_work(), "off again")
	for later in [0, DeckControl.COOLDOWN_TICKS]:  # The bay it left by is free again.
		home.deck.update(NetworkTime.tick + later)
	ship = _launch()
	assert_eq(ship.cargo.units(WATER), 100)
	assert_eq(CargoRun.destination(galaxy, run), other)
	var moved := ZoneTransfer.move(ship, there, Transform3D(Basis(), Vector3(0, 0, 9000)), Vector3.ZERO, Vector3.ZERO)
	ship.free()
	_dock(moved, other)
	assert_true(_work(), "sells")
	assert_eq([int(run.params.sold), _market(other).stock(WATER)], [100, 300])
	assert_eq(_market(home).fund().balance, 100_000 + int(run.params.earned))


func test_where_it_was_going_anyway_it_trades_first_and_then_stays_in() -> void:
	var ship := _shuttle(there, Vector3(0, 0, 30_000))
	var raider := _ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	assert_true(_look())
	assert_eq(CargoRun.destination(galaxy, run), other)
	_dock(ship, other)
	raider.place(Transform3D(Basis(), other.global_position + Vector3(9000, 0, 0)))
	other.detected_ships.append(raider)
	assert_true(_work())
	assert_eq(run.params.sold, 100)
	assert_true(_work(), "it doesn't launch into them")
	assert_eq(_pilot().current_ship, other)


func test_without_room_it_waits_beside_the_shelter() -> void:
	var ship := _shuttle()
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	assert_true(_look())
	ship.place(Transform3D(Basis(), BayApproach.to(home, ship.global_position)[0]))
	assert_true(CargoRun.may_ask(ship, home))
	for hangar in ShipStorage.all_of(home):
		hangar._based_out.clear()
		hangar.capacity = 0
	assert_false(CargoRun.may_ask(ship, home))
	assert_eq(CargoRun.trouble(ship, run, galaxy), "", "and it doesn't turn back for that")


func test_a_guard_is_paid_when_it_docks_at_its_shelter() -> void:
	var ship := _shuttle()
	galaxy.state.economy.ledger.open_with(Account.Owner.FACTION, ea.faction_id, 100_000)
	var ann := _fly_player(_ship(SHUTTLE, ea, ship, Vector3(0, 1000, 0)), "Ann")  # Unarmed: it runs.
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	assert_true(_look())
	for i in 120:
		galaxy.escort_pay.check()
	assert_eq(galaxy.state.economy.wallet_of(ann).balance, 0)
	_dock(ship, home)
	assert_eq(galaxy.state.economy.wallet_of(ann).balance, 100)


# Hyperspace -----------------------------------------------------------------------------

func test_in_hyperspace_it_runs_only_once_hit_and_past_the_gate() -> void:
	var ship := _shuttle(hyperspace, Vector3(12_000, 0, 16_000))  # 80 km short of There's beacon.
	var way := (there.hyperspace_point - ship.global_position).normalized()
	ship.linear_velocity = way * 700.0
	var tree := TreeRunner.of(TREE, _pilot())
	tree.tick(3)
	assert_true(_pilot().ai_pilot.following_beam_to(there.hyperspace_point))
	var raider := _ship(RAIDER, raiders, ship, way.cross(Vector3.UP) * 1000.0)
	_wait(30)
	tree.tick()
	assert_false(CargoAlarm.is_running(run), "seen is not enough")
	ship.health -= 10
	_wait(30)
	tree.tick(3)
	assert_true(CargoAlarm.is_running(run))
	assert_eq(int(run.params.refuge_id), 0)
	var flies := _pilot().ai_pilot.beam_way(ship)
	assert_almost_eq(flies.dot(way), sqrt(0.5), 0.01, "on, but")
	assert_lt(flies.dot(ship.global_position.direction_to(raider.global_position)), -0.7, "away from them")
	_gone(raider)
	_wait(CargoAlarm.CLEAR_TICKS)
	tree.tick(3)
	assert_false(CargoAlarm.is_running(run))
	assert_true(_pilot().ai_pilot.following_beam_to(there.hyperspace_point), "back to its way")


func test_hit_with_no_hostile_in_sight_or_at_the_exit_it_flies_on() -> void:
	var ship := _shuttle(hyperspace, Vector3(12_000, 0, 16_000))
	assert_false(_look(true), "a stray shot")
	var raider := _ship(RAIDER, raiders, ship, Vector3(1000, 0, 0))
	ship.place(Transform3D(Basis(), there.hyperspace_point + Vector3(0, 0, -10_000)))
	raider.place(Transform3D(Basis(), ship.global_position + Vector3(1000, 0, 0)))
	assert_false(_look(true), "the gate opens for it")


func test_one_that_ran_past_the_gate_and_came_out_in_a_system_flies_to_its_station() -> void:
	var ship := _shuttle(hyperspace, Vector3(12_000, 0, 16_000))
	_ship(RAIDER, raiders, ship, Vector3(1000, 0, 0))
	assert_true(_look(true))
	var out := ZoneTransfer.move(ship, there, Transform3D(Basis(), Vector3(0, 0, 9000)), Vector3.ZERO, Vector3.ZERO)
	ship.free()
	var tree := TreeRunner.of(TREE, _pilot())
	tree.tick(3)
	assert_false(CargoAlarm.is_running(run))
	assert_false(_pilot().ai_pilot.following_beam())
	assert_eq(_pilot().current_ship, out)


func test_it_stops_flying_past_when_its_order_ends() -> void:
	# Nothing slows a ship in hyperspace by itself.
	var ship := _shuttle(hyperspace, Vector3(12_000, 0, 16_000))
	_ship(RAIDER, raiders, ship, Vector3(1000, 0, 0))
	assert_true(_look(true))
	var tree := TreeRunner.of(TREE, _pilot())
	tree.tick(3)
	assert_true(_pilot().ai_pilot.following_beam())
	galaxy.state.objectives.cancel(run.id)
	tree.tick(3)
	assert_false(_pilot().ai_pilot.following_beam())


# Found in review ------------------------------------------------------------------------

func test_after_the_ten_minutes_a_threat_met_much_later_counts_again() -> void:
	# It sat aboard a station meanwhile, where nobody looks round.
	var ship := _shuttle()
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	assert_true(_look())
	_wait(CargoAlarm.LONGEST_TICKS)
	assert_false(_look())
	_wait(CargoAlarm.LONGEST_TICKS)
	_look()
	assert_true(_look())


func test_the_wait_beside_a_full_station_starts_after_the_threat() -> void:
	var ship := _shuttle(there, Vector3(0, 0, 30_000))  # Its shelter is where it is bound for.
	for hangar in ShipStorage.all_of(other):
		hangar._based_out.clear()
		hangar.capacity = 0
	ship.place(Transform3D(Basis(), BayApproach.to(other, ship.global_position)[0]))
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	var tree := TreeRunner.of(TREE, _pilot())
	tree.tick(2)
	assert_true(CargoAlarm.is_running(run))
	_wait(CargoAlarm.LONGEST_TICKS)
	tree.tick(2)
	assert_false(CargoAlarm.is_running(run))
	assert_eq(run.params.step, CargoRun.Step.SELL, "it doesn't turn back at once")
	_wait(CargoRun.PATIENCE_TICKS)
	tree.tick(2)
	assert_eq(run.params.step, CargoRun.Step.HOME)


func test_a_guard_at_the_edge_does_not_make_it_waver() -> void:
	var ship := _shuttle()
	_ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	var fury := _ship(STARFURY, ea, ship, Vector3(0, EscortDuty.LEASH * 1.1, 0))
	_fly_player(fury, "Ann")
	assert_true(_look())
	fury.place(Transform3D(Basis(), ship.global_position + Vector3(0, EscortDuty.LEASH * 0.95, 0)))
	assert_true(_look(), "not quite with it yet")
	fury.place(Transform3D(Basis(), ship.global_position + Vector3(0, EscortDuty.LEASH * 0.7, 0)))
	assert_false(_look())
	fury.place(Transform3D(Basis(), ship.global_position + Vector3(0, EscortDuty.LEASH * 0.95, 0)))
	assert_false(_look(), "still with it")


func test_a_warship_without_a_hangar_for_it_is_no_place_to_dock() -> void:
	var ship := _shuttle()
	var warship := _ship(BIG_BAYS, ea, ship, Vector3(0, 0, -9000))
	for hangar in ShipStorage.all_of(warship):
		hangar.accepts = [&"b5:nothing"] as Array[StringName]
	ship.place(Transform3D(Basis(), BayApproach.to(warship, ship.global_position)[0]))
	assert_eq(ShipStorage.refusal(warship, ship), "", "nobody would refuse it, but it and its goods would be gone")
	assert_false(CargoRun.may_ask(ship, warship))


func test_it_shelters_aboard_a_warship_and_goes_on_from_there() -> void:
	var ship := _shuttle()
	var warship := _ship(BIG_BAYS, ea, ship, Vector3(0, 0, -9000))
	var raider := _ship(RAIDER, raiders, ship, Vector3(6000, 0, 0))
	assert_true(_look())
	ship.place(Transform3D(Basis(), BayApproach.to(warship, ship.global_position)[0]))
	assert_not_null(ShipStorage.for_ship(warship, ship), "it can take it")
	_dock(ship, warship)
	assert_true(_work(), "stays in")
	assert_eq(run.params.step, CargoRun.Step.SELL)
	_gone(raider)
	_wait(CargoAlarm.CLEAR_TICKS)
	assert_false(_work())
	ship = _launch()
	assert_eq(ship.cargo.units(WATER), 100)
	assert_eq(CargoRun.destination(galaxy, run), other)


func test_an_undisturbed_flight_up_the_beam_is_not_restarted_every_tick() -> void:
	# A task tried first and failing still runs its _exit: OutrunThreat's halted the flight.
	_shuttle(hyperspace, Vector3(12_000, 0, 16_000))
	var tree := TreeRunner.of(TREE, _pilot())
	tree.tick(3)
	var pilot := _pilot().ai_pilot
	assert_true(pilot.following_beam_to(there.hyperspace_point))
	pilot.follow_beam(there.hyperspace_point, 1234.0)  # Told apart from the tree's own.
	tree.tick(3)
	assert_eq((pilot._manoeuvre as BeamFlight).short, 1234.0)
