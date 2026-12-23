extends GutTest
## Escorts, step 4 (#70; owner, 2026-12-23): a station's commander sends fighters with
## its cargo shuttles while its side remembers hostiles in the system (CommanderEscort),
## up to doctrine's escort_fighters, never one its patrols want. Only within one system.

const FIGHTER := &"b5:aurora_starfury"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"

var galaxy: Galaxy
var system: System
var ea: Faction
var home: Ship
var other: Ship


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	ea.doctrine = FactionDoctrine.new()
	ea.doctrine.escort_fighters = 2
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	home = _station("Home", Vector3.ZERO)
	other = _station("Other", Vector3(0, 0, -60_000))
	_stock(FIGHTER, 5)


func _station(title: String, at: Vector3) -> Ship:
	var s: Ship = Content.instantiate(&"b5:ea_trade_station")
	s.ship_id = galaxy.ids.next_ship()
	s.name = title
	system.add_station(s)
	s.place(Transform3D(Basis(), at))
	s.faction_id = ea.faction_id
	return s


func _stock(id: StringName, count: int) -> void:
	for i in count:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = id
		(home.get_component(ShipStorage) as ShipStorage).stored().append(r)


## [param count] pilots of Home's air group aboard it.
func _pilots(count: int) -> Array[Character]:
	var out: Array[Character] = []
	for i in count:
		var id := galaxy.ids.next_pilot()
		galaxy.state.air_groups.add(home.ship_id, "Wing", id)
		var c := home.spawn_crew(Character.pilot_data("Pilot %d" % id, ea.faction_id, 1, id))
		galaxy.state.air_groups.tag(c)
		out.append(c)
	return out


## A run of Home's at [param step], its shuttle out in space unless [param aboard].
func _run(step := CargoRun.Step.SELL, aboard := false) -> Objective:
	var pilot_id := galaxy.ids.next_pilot()
	var craft_id := galaxy.ids.next_ship()
	if not aboard:
		var ship: Ship = Content.instantiate(SHUTTLE)
		ship.ship_id = craft_id
		ship.name = "Shuttle %d" % craft_id
		ship.faction_id = ea.faction_id
		system.add_ship(ship)
		ship.place(Transform3D(Basis(), Vector3(0, 0, -5000 - 500 * craft_id)))
	return galaxy.state.objectives.assign(Objective.Type.CARGO_RUN, 0, pilot_id, ea.faction_id, {
		"anchor_ship_id": home.ship_id, "system": "Here", "from_id": home.ship_id, "to_id": other.ship_id,
		"good": WATER, "units": 1, "step": step, "craft_id": craft_id, "craft_type": String(SHUTTLE),
		"sold": 0, "spent": 0, "earned": 0}, "Run")


func _threat() -> void:
	ea.system_threats.get_or_add("Here", {})[900] = {"seen": 0.0, "local": Vector3.ZERO}


func _patrol(slots: int) -> Objective:
	return galaxy.state.objectives.post(Objective.Type.PATROL, 0, ea.faction_id, slots,
			{"anchor_ship_id": home.ship_id, "system": "Here", "route": [Vector3(3000, 0, 0)]}, "Patrol")


func _send() -> Array[Objective]:
	return CommanderEscort.send(galaxy, home)


func test_two_go_with_a_shuttle_when_hostiles_are_remembered() -> void:
	_pilots(4)
	var run := _run()
	assert_eq(_send(), [] as Array[Objective], "nothing to fear")
	_threat()
	var sent := _send()
	assert_eq(sent.size(), 1)
	assert_eq(sent[0].type, Objective.Type.ESCORT)
	assert_eq(sent[0].params.charge_id, run.params.craft_id)
	assert_eq(sent[0].params.anchor_ship_id, home.ship_id)
	assert_eq(sent[0].claims.size(), 2, "not all four")


func test_hostiles_in_another_system_are_not_on_the_way() -> void:
	_pilots(2)
	_run()
	ea.system_threats["Elsewhere"] = {900: {"seen": 0.0, "local": Vector3.ZERO}}
	assert_eq(_send(), [] as Array[Objective])


func test_doctrine_says_how_many() -> void:
	_pilots(3)
	_run()
	_threat()
	assert_eq(FactionDoctrine.new().escort_fighters, 0, "none unless its doctrine says so")
	ea.doctrine.escort_fighters = 0
	assert_eq(_send(), [] as Array[Objective])
	ea.doctrine.escort_fighters = 1
	assert_eq(_send()[0].claims.size(), 1)


func test_the_patrol_comes_first() -> void:
	_pilots(3)
	_patrol(3)
	_run()
	_threat()
	assert_eq(_send(), [] as Array[Objective], "the shuttle goes alone")
	_pilots(1)
	assert_eq(_send()[0].claims.size(), 1, "one to spare")


func test_a_shuttle_still_aboard_or_on_its_way_home_gets_none() -> void:
	_pilots(4)
	_threat()
	_run(CargoRun.Step.SELL, true)
	assert_eq(_send(), [] as Array[Objective], "not out yet")
	_run(CargoRun.Step.HOME)
	assert_eq(_send(), [] as Array[Objective], "nearly done")


func test_a_run_gets_one_escort_only() -> void:
	_pilots(5)
	_threat()
	_run()
	var order := _send()[0]
	assert_eq(_send(), [] as Array[Objective], "it has one")
	for id: int in order.claims.duplicate():
		EscortDuty.lost(galaxy, id)
	assert_true(order.is_closed())
	assert_eq(_send(), [] as Array[Objective], "nobody replaces them (owner)")
	_run()
	assert_eq(_send().size(), 1, "another run's shuttle does get one")


func test_no_more_go_than_there_are_fighters() -> void:
	# Two wait to launch: the fighters left are theirs, and another pilot sent out
	# would take a cargo shuttle.
	(home.get_component(ShipStorage) as ShipStorage).stored().clear()
	_stock(FIGHTER, 2)
	_stock(SHUTTLE, 3)
	var early := _pilots(1)  # Aboard before them, and busy till now.
	var held := galaxy.state.objectives.assign(Objective.Type.CARGO_RUN, 0, early[0].pilot_id, ea.faction_id,
			_run(CargoRun.Step.SELL, true).params, "Busy")
	_pilots(2)
	_threat()
	_run()
	assert_eq(_send()[0].claims.size(), 2)
	galaxy.state.objectives.cancel(held.id)
	_run()
	assert_eq(_send(), [] as Array[Objective], "both fighters are spoken for")


func test_a_pilot_with_orders_never_takes_a_cargo_shuttle() -> void:
	# A Starfury that has flown docks behind the shuttles in the hangar's list.
	var stored := (home.get_component(ShipStorage) as ShipStorage).stored()
	stored.clear()
	_stock(SHUTTLE, 2)
	_stock(FIGHTER, 1)
	var pilots := _pilots(2)
	var picked := ShipLaunch.choose_craft(home, pilots[0])
	assert_gt(picked, 0, "numbered, or 0 would launch the first of any kind")
	assert_eq(stored[2].object_id, picked, "the Starfury")
	stored.remove_at(2)
	assert_eq(ShipLaunch.choose_craft(home, pilots[1]), ShipLaunch.NO_FIGHTER)
	_patrol(1)
	galaxy.state.objectives.claim(galaxy.state.objectives.all()[0].id, pilots[1].pilot_id, ea, galaxy.factions, home.ship_id)
	assert_ne(CrewOrders.launch_for_orders(pilots[1], galaxy, ShipLaunch.NO_FIGHTER), "", "it stays aboard")
	assert_eq(stored.size(), 2)


func test_reinforcements_keep_the_pilots_they_are_waiting_for() -> void:
	_pilots(3)
	_run()
	_threat()
	var help := galaxy.state.objectives.post(Objective.Type.REINFORCE, 0, ea.faction_id, 2,
			{"anchor_ship_id": home.ship_id, "home": "Here", "system": "Elsewhere"}, "Reinforce")
	assert_eq(_send()[0].claims.size(), 1, "two of the three are wanted elsewhere")
	assert_eq(help.open_slots(), 2)


func test_a_player_commanded_station_keeps_its_memory_of_hostiles_up_to_date() -> void:
	_pilots(2)
	_run()
	_threat()  # Seen at 0 s, and nobody has looked since.
	var saved := NetworkTime._tick
	NetworkTime._tick = int((ThreatMemory.FORGET_SECONDS + 60.0) / NetworkTime.ticktime)
	var ann := home.spawn_crew(Character.pilot_data("Ann", ea.faction_id, 1, galaxy.ids.next_pilot(), 1))
	for console: Console in home.find_children("*", "Console", true, false):
		if console.get_capability(CommandCapability):
			console.occupy(ann)
	assert_true(ann.is_player())
	var escorts := func() -> int: return galaxy.state.objectives.all().filter(
			func(o: Objective) -> bool: return o.type == Objective.Type.ESCORT).size()
	CargoDesk.run_zone(galaxy, system)
	assert_eq(ea.system_threats, {}, "forgotten after 20 minutes")
	assert_eq(escorts.call(), 0)
	NetworkTime._tick = saved


func test_the_desk_sends_them_unless_its_player_stopped_the_runs() -> void:
	_pilots(2)
	_threat()
	_run()
	var desk := home.get_component(CargoDesk) as CargoDesk
	assert_eq(desk.send_escorts(galaxy), [] as Array[Objective], "nobody commands")
	var who := home.spawn_crew(Character.pilot_data("Cmdr", ea.faction_id, 1, galaxy.ids.next_pilot()))
	for console: Console in home.find_children("*", "Console", true, false):
		if console.get_capability(CommandCapability):
			console.occupy(who)
	assert_eq(desk.commander(), who)
	assert_eq(desk.send_escorts(galaxy).size(), 1)


func test_the_command_tree_sends_escorts_before_it_sends_more_shuttles() -> void:
	var root: BTTask = (load("res://ai/roles/command.tres") as BehaviorTree).root_task
	var scripts := []
	for i in root.get_child_count():
		scripts.append((root.get_child(i).get_script() as Script).resource_path.get_file()
				if root.get_child(i).get_script() else "")
	assert_has(scripts, "send_escorts.gd")
	assert_lt(scripts.find("post_reinforcements.gd"), scripts.find("send_escorts.gd"), "after what comes first")
	assert_lt(scripts.find("send_escorts.gd"), scripts.find("send_cargo_runs.gd"))


func test_the_jovian_stations_send_two() -> void:
	for id: StringName in [&"b5:testbox", &"b5:sandbox"]:
		for f in (load(Content.path_of(id)) as Scenario).factions:
			if f.name in ["Jovian Colonies", "Babylon 5"]:
				assert_eq(f.doctrine.escort_fighters, 2, "%s: %s" % [id, f.name])
