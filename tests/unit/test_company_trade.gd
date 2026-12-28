extends GutTest
## Trading companies (CompanyTrade; owner, 2026-12-25): Interplanetary Expeditions, based at Io's
## station, with 50,000 credits and two cargo shuttles whose NPCs buy and sell wherever it pays.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const ORE := &"b5:common_ore"
const PARTS := &"b5:machined_parts"
const IPX := "Interplanetary Expeditions"

var galaxy: Galaxy
var system: System
var ea: Faction
var company: Faction
var base: Ship
var second: Ship
var third: Ship
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


# A small world: ore is dear at Second, parts are cheap there and dear at Third.
func _small_world(pilots := 1) -> void:
	ea = galaxy.factions.create("Earth Alliance", true)
	var colony := galaxy.factions.create("Colony", true, false, ea)
	company = galaxy.factions.create(IPX, true, false, ea)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	base = _station("Base", Vector3.ZERO, colony, {ORE: 1000, PARTS: 1000})
	second = _station("Second", Vector3(0, 0, 80_000), colony, {ORE: 0, PARTS: 1000})
	third = _station("Third", Vector3(0, 80_000, 80_000), colony, {ORE: 1000, PARTS: 0})
	company.base_id = base.ship_id
	company.fleet_size = pilots
	galaxy.state.economy.ledger.mint(_treasury(), 50_000, "test")
	for i in 2:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = SHUTTLE
		r.faction_id = company.faction_id
		r.ownership = ShipOwnership.for_faction(company.faction_id, base.ship_id)
		_hangar(base).put(r)
	for i in pilots:
		base.spawn_crew(Character.pilot_data("Pilot %d" % i, company.faction_id, 1, galaxy.ids.next_pilot()))


func _station(title: String, at: Vector3, faction: Faction, stock: Dictionary) -> Ship:
	var s: Ship = Content.instantiate(&"b5:ea_trade_station")
	s.ship_id = galaxy.ids.next_ship()
	s.name = title
	system.add_station(s)
	s.place(Transform3D(Basis(), at))
	s.faction_id = faction.faction_id
	var held: Dictionary[StringName, int] = {}
	held.assign(stock)
	_market(s).open({ORE: 1000, PARTS: 1000} as Dictionary[StringName, int], held)
	galaxy.state.economy.ledger.mint(_market(s).fund(), 100_000, "test")
	return s


func _market(s: Ship) -> Market:
	return s.get_component(Market) as Market


func _hangar(s: Ship) -> ShipStorage:
	return s.get_component(ShipStorage) as ShipStorage


func _treasury() -> Account:
	return galaxy.state.economy.treasury(company)


func _pilots(at: Ship) -> Array[Character]:
	return CompanyTrade._pilots(company, at)


func _runs() -> Array[Objective]:
	return galaxy.state.objectives.all().filter(func(o: Objective) -> bool: return CargoRun.is_companys(o))


## The pilot at [param at] does what their run asks there; false when it is time to fly.
func _work(at: Ship) -> bool:
	var pilot := _pilots(at)[0]
	TakeOrders.claim(pilot, galaxy)
	return TreeRunner.of(preload("res://ai/trees/work_cargo_run.tres"), pilot).tick() == BT.SUCCESS


func _fly(from: Ship, to: Ship) -> void:
	var id := _pilots(from)[0].pilot_id
	assert_eq(CrewOrders.launch_for_orders(_pilots(from)[0], galaxy), "", "launched")
	var ship := galaxy.zones.character_by_pilot_id(id).current_ship
	ship.is_spawning = false
	assert_true(DockingPolicy.bring_aboard(to, ship), "docked at " + to.name)
	ship.free()


# Trading ------------------------------------------------------------------------

func test_cargo_left_in_its_ship_is_sold_only_once_a_run_takes_the_ship() -> void:
	_small_world()
	_market(base).hold.remove(PARTS, 100)  # So it buys some.
	var lot := CargoLot.of(CargoLot.Payer.PLAYER, 9).with(PARTS, 5, 5)
	for record in CompanyTrade._free_ships(galaxy, company, base):
		record.cargo = ObjectRecord.Cargo.new()
		record.cargo.units = {PARTS: 5} as Dictionary[StringName, int]
		record.cargo.lots.assign([lot.copy()])
	var pilot := _pilots(base)[0]
	galaxy.state.economy.ledger.sink(_treasury(), _treasury().balance, "test")  # No money: no run.
	assert_null(CompanyTrade._send(galaxy, company, base, pilot))
	for record in CompanyTrade._free_ships(galaxy, company, base):
		assert_eq(record.cargo.units, {PARTS: 5} as Dictionary[StringName, int], "nobody took it")
	galaxy.state.economy.ledger.mint(_treasury(), 50_000, "test")
	assert_not_null(CompanyTrade._send(galaxy, company, base, pilot))
	assert_gt(galaxy.state.economy.ledger.account(Account.Owner.PLAYER, 9).balance, 0, "sold for them now")


func test_it_buys_at_its_base_and_sells_elsewhere_with_its_own_money() -> void:
	_small_world()
	_market(base).hold.remove(PARTS, 1000)  # So ore is what pays.
	_market(second).hold.remove(PARTS, 1000)
	CompanyTrade.run_zone(galaxy, system)
	var run := _runs()[0]
	assert_eq([run.params.good, run.params.from_id, run.params.to_id], [ORE, base.ship_id, second.ship_id])
	var fund := _market(base).fund().balance
	assert_true(_work(base), "loads")
	var spent := 50_000 - _treasury().balance
	assert_gt(spent, 0)
	assert_eq(_market(base).fund().balance, fund + spent, "the station it is based at is paid like any other")
	assert_false(_work(base), "nothing more here")
	_fly(base, second)
	assert_true(_work(second), "sells")
	assert_gte(_treasury().balance, 50_000 + CommanderCargo.MIN_PROFIT)
	assert_true(_work(second), "the run ends there, not back at its base")
	assert_true(run.is_closed())
	assert_eq(_pilots(second).size(), 1)


func test_the_next_run_starts_where_the_last_one_ended() -> void:
	_small_world()
	_fly_empty_to_second()
	CompanyTrade.run_zone(galaxy, system)
	var run := _runs().filter(func(o: Objective) -> bool: return not o.is_closed())[0] as Objective
	assert_eq([run.params.good, run.params.from_id, run.params.to_id], [PARTS, second.ship_id, third.ship_id])


func _fly_empty_to_second() -> void:
	var pilot := _pilots(base)[0]
	assert_eq(ShipLaunch.launch(base, pilot, galaxy.ids, _craft_id()), "")
	var ship := galaxy.zones.character_by_pilot_id(pilot.pilot_id).current_ship
	ship.is_spawning = false
	assert_true(DockingPolicy.bring_aboard(second, ship))
	ship.free()


func _craft_id() -> int:
	var record := CompanyTrade._free_ships(galaxy, company, base)[0]
	if record.object_id == 0:
		record.object_id = galaxy.ids.next_ship()
	return record.object_id


func test_two_pilots_never_promise_the_same_money_or_ship() -> void:
	_small_world(2)
	CompanyTrade.run_zone(galaxy, system)
	var runs := _runs()
	assert_eq(runs.size(), 2)
	if runs.size() < 2:
		return
	assert_ne(runs[0].params.craft_id, runs[1].params.craft_id)
	assert_lte(int(runs[0].params.cost) + int(runs[1].params.cost), 50_000)


func test_what_does_not_sell_is_sold_at_its_base() -> void:
	_small_world()
	CompanyTrade.run_zone(galaxy, system)
	var run := _runs()[0]
	_work(base)
	var to := second if run.params.to_id == second.ship_id else third
	_fly(base, to)
	var ledger := galaxy.state.economy.ledger
	ledger.sink(_market(to).fund(), _market(to).fund().balance, "broke")
	assert_true(_work(to))
	assert_false(_work(to), "its goods aboard, it flies to its base")
	_fly(to, base)
	assert_true(_work(base))
	assert_true(run.is_closed())
	assert_gt(int(run.params.earned), 0)


func test_goods_left_aboard_are_sold_before_anything_is_bought() -> void:
	_small_world()
	var record := _hangar(base).stored()[0]
	var cargo := StoredHold.hold_of(record)
	cargo.add(ORE, cargo.units_that_fit(ORE))
	StoredHold.write_back(record, cargo)  # Frees it.
	_hangar(base).take(_hangar(base).stored()[1])
	CompanyTrade.run_zone(galaxy, system)
	var run := _runs()[0]
	assert_eq([run.params.good, run.params.to_id, run.params.step], [ORE, second.ship_id, CargoRun.Step.SELL])
	assert_false(_work(base), "nothing to load")
	_fly(base, second)
	assert_true(_work(second))
	assert_gt(_treasury().balance, 50_000)


# Kept apart from the station it is based at -------------------------------------

func test_its_ships_and_pilots_are_not_the_stations() -> void:
	_small_world(2)
	base.keep_in_stock = {SHUTTLE: 1} as Dictionary[StringName, int]
	assert_null(CargoRun.free_pilot(galaxy, base), "the station sends none of its pilots")
	assert_eq(ShipSales.offers(base), [] as Array[Dictionary], "nor sells its ships")
	assert_eq(CrewConsoles.available_crew(base, galaxy.state.objectives), [] as Array[Character])
	CompanyTrade.run_zone(galaxy, system)
	assert_eq(CommanderCargo.runs_of(galaxy, base).size(), 0, "nor counts its runs")
	assert_eq(CargoRun.away_from(base, SHUTTLE), 0)


func test_only_its_members_take_its_ships() -> void:
	_small_world(0)
	var record := _hangar(base).stored()[0]
	var ownership := _hangar(base).ownership_of(record)
	var stranger := base.spawn_crew(Character.pilot_data("Stranger", base.faction_id, 1, galaxy.ids.next_pilot(), 7))
	var member := base.spawn_crew(Character.pilot_data("Member", company.faction_id, 1, galaxy.ids.next_pilot(), 8))
	assert_ne(AccessRules.refusal(stranger, ownership), "")
	assert_eq(AccessRules.refusal(member, ownership), "")


func test_its_players_start_at_its_base_only() -> void:
	_small_world(0)
	assert_eq(system.spawn_points_for(company), ["Base"])


# Losses --------------------------------------------------------------------------

func test_a_lost_ship_is_bought_again_from_its_treasury_and_a_pilot_hired() -> void:
	_small_world(2)
	var pilot := _pilots(base)[0]
	assert_eq(ShipLaunch.launch(base, pilot, galaxy.ids, _craft_id()), "")
	var ship := galaxy.zones.character_by_pilot_id(pilot.pilot_id).current_ship
	ship.is_spawning = false
	for c in ship.get_crew():
		c.free()  # Lost away from home, NPCs stay dead.
	ship.destroy()
	CompanyTrade._hire(galaxy, company, base)
	assert_eq(_pilots(base).size(), 1, "nobody without a ship to fly")
	var fund := _market(base).fund().balance
	galaxy.hangar_upkeep.run(_hangar(base), _hangar(base).replacement_seconds)
	assert_eq(_treasury().balance, 50_000 - HangarUpkeep.replacement_price(SHUTTLE))
	assert_eq(_market(base).fund().balance, fund)
	assert_eq(CompanyTrade._free_ships(galaxy, company, base).size(), 2)
	CompanyTrade._hire(galaxy, company, base)
	CompanyTrade._hire(galaxy, company, base)
	assert_eq(_pilots(base).size(), 2, "one hired, and no more than it has ships")


func test_a_pilot_without_a_ship_goes_to_where_one_stands() -> void:
	_small_world(1)
	for record in _hangar(base).stored().duplicate():
		_hangar(base).take(record)
		_hangar(second).put(record)
	CompanyTrade.run_zone(galaxy, system)
	assert_eq(_pilots(second).size(), 1)


# The scenarios -------------------------------------------------------------------

func test_both_open_scenarios_have_it_at_io() -> void:
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
		add_child(world)
		world.scenario_id = id
		assert_true(world.start_new_world())
		var ipx := world.factions.find_by_name(IPX)
		var io: Ship = world.zones.system_for_content(&"b5:sol_system").get_node("ships/Io Trade Station")
		assert_eq([ipx.base_id, ipx.fleet_size], [io.ship_id, 2], id)
		assert_eq(world.state.economy.treasury(ipx).balance, 50_000)
		assert_eq(CompanyTrade._free_ships(world, ipx, io).size(), 2)
		assert_eq(CompanyTrade._pilots(ipx, io).size(), 2)
		var first: Array = world.spawns.spawn_points(ipx).values()[0]
		assert_eq(first, ["Io Trade Station"], "%s: its players' first start (others: test_three_starts.gd)" % id)
		CompanyTrade.run_zone(world, io.get_current_system())
		var runs := world.state.objectives.all().filter(func(o: Objective) -> bool: return CargoRun.is_companys(o))
		assert_gt(runs.size(), 1, "%s: both have something to trade from the start" % id)
		for run: Objective in runs:
			gut.p("%s: %s" % [id, run.description])
		remove_child(world)
		world.free()


func test_a_continued_world_keeps_its_ships_and_base() -> void:
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, 60), OK)
	remove_child(galaxy)
	galaxy.free()
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.continue_world(WorldSave.load_from(store)))
	store.close()
	company = galaxy.factions.find_by_name(IPX)
	base = CompanyTrade._ship(galaxy, company.base_id)
	assert_eq(base.name, &"Io Trade Station")
	assert_eq(company.fleet_size, 2)
	assert_eq(CompanyTrade._free_ships(galaxy, company, base).size(), 2, "not stocked twice")
	assert_eq(_pilots(base).size(), 2)


func test_an_empty_ship_sheltering_from_a_threat_keeps_its_run() -> void:
	_small_world()
	var run := CompanyTrade._send(galaxy, company, base, _pilots(base)[0])
	assert_not_null(run)
	var now := NetworkTime.tick
	galaxy.state.objectives.set_params(run.id, {"step": CargoRun.Step.HOME, "alarm": CargoAlarm.State.RUNS,
			"alarm_since": now, "alarm_seen": now, "refuge_id": base.ship_id, "refuge_system": "Here"})
	_fly_empty(run)
	assert_true(_work(third))
	assert_false(run.is_closed(), "it waits first")
	NetworkTime._tick += CargoAlarm.CLEAR_TICKS
	assert_false(_work(third), "clear: it goes on")
	assert_true(_work(third))
	assert_true(run.is_closed(), "empty, so its next starts here")


## The empty ship of [param run], and its pilot, moved from the base to Third.
func _fly_empty(run: Objective) -> void:
	var record := CargoRun.craft_in(base, run)
	record.cargo = null
	_hangar(base).take(record)
	_hangar(third).put(record)
	var pilot := _pilots(base)[0]
	third.spawn_crew(pilot.serialize())
	pilot.free()
