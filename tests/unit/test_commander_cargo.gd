extends GutTest
## NPC freighters, slice 2 (#63): a station's commander picks its cargo runs by
## profit an hour, keeps no more shuttles out than its station keeps
## (Ship.keep_in_stock), knows its own side's markets live and a neutral's as
## last seen (owner, 2026-12-23), and goes on under a player unless they stop it.

const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"
const FOOD := &"b5:foodstuffs"
const WANTS := {WATER: 1000, FOOD: 1000}

var galaxy: Galaxy
var system: System
var ea: Faction
var home: Ship
var other: Ship
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	home = _station("Home", Vector3.ZERO, {WATER: 1000, FOOD: 500})
	other = _station("Other", Vector3(0, 0, 80_000), {WATER: 0, FOOD: 500})
	home.keep_in_stock = {SHUTTLE: 3} as Dictionary[StringName, int]
	_shuttles(home, 6)
	for i in 5:
		_pilot(home, "Pilot %d" % i)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _station(station_name: String, at: Vector3, stock: Dictionary, faction: Faction = null) -> Ship:
	var s: Ship = Content.instantiate(&"b5:ea_trade_station")
	s.ship_id = galaxy.ids.next_ship()
	s.name = station_name
	system.add_station(s)
	s.place(Transform3D(Basis(), at))
	s.faction_id = (faction if faction else ea).faction_id
	var targets: Dictionary[StringName, int] = {}
	targets.assign(WANTS)
	var held: Dictionary[StringName, int] = {}
	held.assign(stock)
	_market(s).open(targets, held)
	galaxy.state.economy.ledger.mint(_market(s).fund(), 100_000, "test")
	return s


func _shuttles(station: Ship, count: int) -> void:
	for i in count:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = SHUTTLE
		_hangar(station).stored().append(r)


func _pilot(station: Ship, who: String) -> Character:
	var id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(station.ship_id, "Cargo Flight", id)
	var c := station.spawn_crew(Character.pilot_data(who, ea.faction_id, 1, id))
	galaxy.state.air_groups.tag(c)
	return c


func _market(s: Ship) -> Market:
	return s.get_component(Market) as Market


func _hangar(s: Ship) -> ShipStorage:
	return s.get_component(ShipStorage) as ShipStorage


func _send() -> Objective:
	return CommanderCargo.send_one(galaxy, 7, home)


func _set_stock(s: Ship, good: StringName, units: int) -> void:
	s.cargo.remove(good, s.cargo.units(good))
	s.cargo.add(good, units)


# Choosing ---------------------------------------------------------------------

func test_it_sells_what_it_has_where_it_is_wanted() -> void:
	var run := _send()
	assert_not_null(run)
	assert_eq(run.type, Objective.Type.CARGO_RUN)
	assert_eq(run.issuer_id, 7)
	assert_eq(run.params.good, WATER)
	assert_eq([run.params.from_id, run.params.to_id], [home.ship_id, other.ship_id])
	assert_between(int(run.params.units), 1, 1000)
	assert_gte(int(run.params.sell_floor), _market(home).price(WATER), "never sold for less than it is worth at home")


func test_it_fetches_what_it_lacks() -> void:
	_set_stock(home, WATER, 0)
	_set_stock(other, WATER, 1000)
	var run := _send()
	assert_not_null(run)
	assert_eq([run.params.from_id, run.params.to_id], [other.ship_id, home.ship_id])
	assert_gt(int(run.params.buy_limit), 0)
	assert_lte(int(run.params.buy_limit), 20, "never more than it is worth at home")


func test_it_picks_the_better_good() -> void:
	_set_stock(home, FOOD, 1000)
	_set_stock(other, FOOD, 0)
	assert_eq(_send().params.good, FOOD, "24 credits a unit between full and empty, water has 15")


func test_near_beats_far_at_the_same_price() -> void:
	var far := _station("Far", Vector3(0, 0, -400_000), {WATER: 0, FOOD: 500})
	assert_eq(_send().params.to_id, other.ship_id)
	assert_true(CommanderCargo.trip_seconds(home, far) > CommanderCargo.trip_seconds(home, other))


func test_nothing_worth_flying_sends_nothing() -> void:
	_set_stock(other, WATER, 1000)
	assert_null(_send(), "same prices everywhere")
	_set_stock(other, WATER, 960)
	assert_null(_send(), "under CommanderCargo.MIN_PROFIT")


func test_it_never_sends_a_shuttle_on_a_trip_of_weeks() -> void:
	# The Sandbox's moons: hundreds of thousands of km at 250 m/s, until slice 4's autopilot.
	other.place(Transform3D(Basis(), Vector3(0, 0, 4.0e8)))
	assert_null(_send())


func test_goods_over_the_target_are_priced_as_the_market_prices_them() -> void:
	# Prices stop falling at the target: a sum along one straight line was far off.
	_set_stock(home, WATER, 1400)
	_set_stock(other, WATER, 0)
	assert_eq(home.cargo.units(WATER), 1400, "it fits")
	var pilot := CargoRun.free_pilot(galaxy, home)
	var plan := CommanderCargo.best_run(galaxy, home, pilot)
	assert_eq(plan.good, WATER)
	assert_gt(plan.units, 401, "on past the target, where the price bends")
	var real := _market(other).quote_sell(WATER, plan.units) - _market(home).quote_buy(WATER, plan.units)
	assert_almost_eq(plan.profit, real, int(plan.units) * 0.6, "to rounding")


func test_what_a_buyer_will_pay_is_spoken_for() -> void:
	var fund := _market(other).fund()
	galaxy.state.economy.ledger.sink(fund, fund.balance - 9000, "test")
	_set_stock(home, FOOD, 1000)
	_set_stock(other, FOOD, 0)
	var total := 0
	for i in 3:
		var run := _send()
		if run:
			total += _market(other).quote_sell(run.params.good, run.params.units)
	assert_between(total, 8000, 9100, "all it has, once")


func test_one_shuttle_gets_one_order() -> void:
	_hangar(home).stored().resize(1)
	_set_stock(home, FOOD, 1000)
	_set_stock(other, FOOD, 0)
	assert_not_null(_send())
	assert_null(_send(), "its pilot hasn't taken it yet, but it is spoken for")


func test_a_buyer_with_no_money_is_no_buyer() -> void:
	var ledger := galaxy.state.economy.ledger
	ledger.sink(_market(other).fund(), _market(other).fund().balance, "test")
	assert_null(_send())


func test_it_may_spend_its_whole_fund_but_no_more() -> void:
	# Owner, 2026-12-23: no reserve.
	_set_stock(home, FOOD, 0)
	_set_stock(home, WATER, 1000)
	_set_stock(other, WATER, 1000)
	_set_stock(other, FOOD, 1000)
	var fund := _market(home).fund()
	galaxy.state.economy.ledger.sink(fund, fund.balance - 9000, "test")
	var run := _send()
	assert_eq(run.params.good, FOOD)
	assert_almost_eq(_market(other).quote_buy(FOOD, run.params.units), 9000, 90, "to whole credits' rounding")


func test_a_hostile_station_is_no_partner() -> void:
	var raiders := galaxy.factions.create("Raiders")
	galaxy.factions.set_score(raiders, ea, -30)
	other.faction_id = raiders.faction_id
	assert_null(_send())


# How many ----------------------------------------------------------------------

func test_goods_already_on_the_way_count() -> void:
	var first := _send()
	var second := _send()
	if second:
		assert_lte(int(first.params.units) + int(second.params.units), 1000, "no more than it wants, or has")
	var third := _send()
	assert_true(third == null or third.params.good != WATER or int(third.params.units) < int(first.params.units))


func test_another_commander_counts_them_too() -> void:
	# Both would fill Other with water.
	var rival := _station("Rival", Vector3(80_000, 0, 0), {WATER: 1000, FOOD: 500})
	rival.keep_in_stock = {SHUTTLE: 3} as Dictionary[StringName, int]
	_shuttles(rival, 3)
	_pilot(rival, "Rival pilot")
	var first := _send()
	var second := CommanderCargo.send_one(galaxy, 8, rival)
	if second and second.params.to_id == other.ship_id and second.params.good == WATER:
		assert_lte(int(first.params.units) + int(second.params.units), 1000)


func test_no_more_out_than_the_station_keeps() -> void:
	for place in 4:  # Work for more shuttles than it has.
		_station("Dry %d" % place, Vector3(60_000 + 5000 * place, 0, 0), {WATER: 0, FOOD: 500})
	home.cargo.set_target(WATER, 100_000)
	home.cargo.add(WATER, 99_000)
	var sent := 0
	for i in 10:
		if _send():
			sent += 1
	assert_eq(sent, 3)
	assert_eq(CommanderCargo.runs_of(galaxy, home).size(), 3)
	home.keep_in_stock = {} as Dictionary[StringName, int]
	assert_eq(CommanderCargo.fleet_limit(home), 0, "a station that keeps none sends none")


func test_shuttles_away_count_as_kept_so_the_extra_ones_stay_for_sale() -> void:
	assert_eq(_for_sale(), 3)
	var run := _send()
	var pilot := galaxy.zones.character_by_pilot_id(run.assignee_id)
	assert_eq(TakeOrders.claim(pilot, galaxy), run)
	assert_true(TreeRunner.of(preload("res://ai/trees/work_cargo_run.tres"), pilot).tick() == BT.SUCCESS)
	assert_eq(CrewOrders.launch_for_orders(pilot, galaxy), "")
	assert_eq(_hangar(home).stored().size(), 5)
	assert_eq(_for_sale(), 3)


func _for_sale() -> int:
	for offer in ShipSales.offers(home):
		if offer.content_id == SHUTTLE:
			return offer.available
	return 0


func test_no_free_pilot_no_run() -> void:
	for c in home.get_crew():
		galaxy.state.objectives.assign(Objective.Type.TRAVEL, 0, c.pilot_id, ea.faction_id, {}, "elsewhere")
	assert_null(_send())


# What it knows -------------------------------------------------------------------

func test_a_neutral_market_is_known_as_last_seen() -> void:
	var narn := galaxy.factions.create("Narn Regime")
	other.faction_id = narn.faction_id
	home.detected_ships.erase(other)
	assert_eq(MarketMemory.of(ea, other), {}, "never seen: nothing known")
	assert_null(_send())
	home.detected_ships.append(other)
	MarketMemory.observe(galaxy, system)
	home.detected_ships.erase(other)
	_set_stock(other, WATER, 1000)
	assert_eq(MarketMemory.of(ea, other)[WATER][1], 0, "as it was when seen")
	assert_eq(_send().params.to_id, other.ship_id)


## A freed ship can be listed for a while: what is after it in the list still counts.
func test_a_freed_ship_of_its_side_does_not_blind_it() -> void:
	var narn := galaxy.factions.create("Narn Regime")
	other.faction_id = narn.faction_id
	var gone := SpaceObject.new()
	ea.owned_ships.push_front(gone)
	gone.free()
	assert_eq(MarketMemory.of(ea, other), {}, "nobody left sees it")
	home.detected_ships.append(other)
	assert_eq(MarketMemory.of(ea, other)[WATER][1], 0, "its live station sees it")


func test_its_own_side_is_known_live() -> void:
	var colonies := galaxy.factions.create("Jovian Colonies", true, false, ea)
	other.faction_id = colonies.faction_id
	home.detected_ships.erase(other)
	_set_stock(other, WATER, 123)
	assert_eq(MarketMemory.of(ea, other)[WATER][1], 123)


# Who commands ---------------------------------------------------------------------

func _command() -> Console:
	return home.get_node("Consoles/StationCommand") as Console


func _player() -> Character:
	var data := Character.pilot_data("Ann", ea.faction_id, 1, galaxy.ids.next_pilot(), 3, 5)
	var c := home.spawn_crew(data)
	assert_true(c.is_player())
	return c


func test_the_commander_tree_sends_runs() -> void:
	var cmdr := home.spawn_crew(Character.pilot_data("Cmdr", ea.faction_id, 0, galaxy.ids.next_pilot(), 0, 5))
	_command().occupy(cmdr)
	var task: BTAction = preload("res://ai/tasks/command/send_cargo_runs.gd").new()
	var tree := BehaviorTree.new()
	tree.root_task = task
	TreeRunner.of(tree, cmdr).tick()
	assert_eq(CommanderCargo.runs_of(galaxy, home).size(), 1)
	var ids := {}
	for t in _tasks(load("res://ai/roles/command.tres").root_task):
		ids[t.get_script()] = true
	assert_true(ids.has(task.get_script()), "it is in the commander's tree")


func _tasks(task: BTTask) -> Array[BTTask]:
	var out: Array[BTTask] = [task]
	for i in task.get_child_count():
		out.append_array(_tasks(task.get_child(i)))
	return out


func test_runs_go_on_under_a_player_until_they_stop_them() -> void:
	# Owner, 2026-12-23: they continue, with an off switch.
	var ann := _player()
	_command().occupy(ann)
	galaxy.economy_tick.zone_ticked.emit(system, 60.0)
	assert_gt(CommanderCargo.runs_of(galaxy, home).size(), 0)
	for run in CommanderCargo.runs_of(galaxy, home):
		galaxy.state.objectives.cancel(run.id)
	var desk := home.get_component(CargoDesk) as CargoDesk
	assert_eq(desk.set_runs(ann, false), "")
	galaxy.economy_tick.zone_ticked.emit(system, 60.0)
	assert_eq(CommanderCargo.runs_of(galaxy, home).size(), 0)
	assert_eq(desk.set_runs(ann, true), "")
	galaxy.economy_tick.zone_ticked.emit(system, 60.0)
	assert_gt(CommanderCargo.runs_of(galaxy, home).size(), 0)


func test_only_who_commands_the_station_may_stop_them() -> void:
	var ann := _player()
	var desk := home.get_component(CargoDesk) as CargoDesk
	assert_ne(desk.set_runs(ann, false), "", "aboard, not at the console")
	assert_ne(desk.set_runs(null, false), "")
	assert_false(desk.stopped)


func test_an_npc_commander_starts_them_again() -> void:
	var ann := _player()
	_command().occupy(ann)
	var desk := home.get_component(CargoDesk) as CargoDesk
	desk.set_runs(ann, false)
	_command().vacate(ann)
	assert_null(desk.think(galaxy), "nobody commands")
	var cmdr := home.spawn_crew(Character.pilot_data("Cmdr", ea.faction_id, 0, galaxy.ids.next_pilot(), 0, 5))
	_command().occupy(cmdr)
	assert_not_null(desk.think(galaxy))
	assert_false(desk.stopped)


func test_clients_are_told_whether_runs_are_stopped() -> void:
	var desk := home.get_component(CargoDesk) as CargoDesk
	desk.stopped = true
	var state: Variant = desk.get_state()
	desk.stopped = false
	desk.apply_state(state)
	assert_true(desk.stopped)


func test_the_switch_shows_only_at_the_command_console() -> void:
	var ann := _player()
	var panel := CargoDeskPanel.new()
	add_child_autofree(panel)
	panel.refresh(ann)
	assert_false(panel.visible)
	_command().occupy(ann)
	panel.refresh(ann)
	assert_true(panel.visible)
	assert_true(panel.button_pressed, "on")
	watch_signals(panel)
	panel.button_pressed = false
	assert_signal_emitted_with_parameters(panel, "runs_requested", [home, false])


func test_babylon_5_has_a_desk_too() -> void:
	var b5: Ship = Content.instantiate(&"b5:babylon_5")
	autofree(b5)
	assert_not_null(b5.get_component(CargoDesk))


# Between systems ------------------------------------------------------------------

func test_between_systems_it_leaves_room_and_some_money_for_players() -> void:
	# Owner, 2026-12-24 (#73): a new trader's profit was gone after two runs.
	var view := {"fund": 50_000.0, "goods": {
		WATER: {"stock": 900, "target": 1000, "buys": 100, "sells": 900},
		FOOD: {"stock": 100, "target": 1000, "buys": 900, "sells": 100}}}
	var left := CommanderCargo.leave_room(view)
	assert_eq(left.goods[WATER].sells, 400, "takes a seller down to half its target")
	assert_eq(left.goods[WATER].buys, 0, "and fills a buyer to a quarter")
	assert_eq(left.goods[FOOD].sells, 0)
	assert_eq(left.goods[FOOD].buys, 150)
	assert_eq(left.fund, 50_000.0 - CommanderCargo.KEPT_CREDITS)
	assert_eq(view.goods[WATER].sells, 900, "the view itself is as it was")


func test_within_a_system_it_may_take_it_all() -> void:
	_set_stock(home, WATER, 400)  # Under half its target.
	assert_not_null(_send())
