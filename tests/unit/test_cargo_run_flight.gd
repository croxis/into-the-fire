extends GutTest
## NPC freighters, slice 1 (#63): a CARGO_RUN flown from start to finish by the
## station's pilot with its own brain (the crew and pilot trees), between two trade
## stations close together. What each step does is in test_cargo_run.gd.

const Ticks := preload("res://tests/unit/ticks.gd")
const WATER := &"b5:water"
const MAX_TICKS := 60 * 60 * 6

var galaxy: Galaxy
var system: System
var ea: Faction
var _saved_tick := 0
var _tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_tick = 0
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)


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


func _market(s: Ship) -> Market:
	return s.get_component(Market) as Market


## Runs ticks until [param run] is over; how many it took. NetworkTime.tick
## moves with them, since the trees and the deck read it.
func _until_over(run: Objective) -> int:
	var from := _tick
	while not run.is_closed() and _tick - from < MAX_TICKS:
		NetworkTime._tick = _tick
		await Ticks.run(20, _tick, 10)
		_tick += 20
	return _tick - from


## It circled the approach point for good from these ways in (2026-12-23): its side
## jets are too weak to bend its path at the speed its brakes allowed.
func test_a_cargo_shuttle_lines_up_and_docks_from_any_side() -> void:
	var shuttles := []  # Untyped: they are freed as they dock.
	var pilots := []
	var stations: Array[Ship] = []
	var ways: Array[Vector3] = [Vector3(0.3, 0.1, 1).normalized(), Vector3(0, 1, 0.2).normalized()]
	for i in ways.size():
		var station := _station("Station %d" % i, Vector3(i * 30000.0, 0, 0), 200)
		var ship: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
		ship.ship_id = galaxy.ids.next_ship()
		ship.faction_id = ea.faction_id
		system.add_ship(ship)
		ship.place(Transform3D(Basis.looking_at(-ways[i]), station.global_position + ways[i] * 3000.0))
		ship.linear_velocity = -ways[i] * 180.0
		var pilot := ship.spawn_crew(Character.pilot_data("Ens %d" % i, ea.faction_id, 1, galaxy.ids.next_pilot()))
		(ship.find_children("ConsoleHelm", "", true, false)[0] as Console).occupy(pilot)
		assert_true(pilot.ai_pilot.dock(station, ship.global_position, station.deck.request_dock(ship)))
		shuttles.append(ship)
		pilots.append(pilot)
		stations.append(station)
	var out := func(ship: Variant) -> bool: return is_instance_valid(ship) and not ship.is_queued_for_deletion()
	var going_in := [false, false]
	while _tick < 60 * 150 and (out.call(shuttles[0]) or out.call(shuttles[1])):
		NetworkTime._tick = _tick
		await Ticks.run(20, _tick, 10)
		_tick += 20
		for i in shuttles.size():
			if not going_in[i] and out.call(shuttles[i]) and pilots[i].ai_pilot.is_going_in():
				going_in[i] = true
				stations[i].deck.request_dock(shuttles[i])  # As DockIn does, once.
	for i in shuttles.size():
		assert_false(out.call(shuttles[i]), "docked, from %s" % ways[i])


func test_a_pilot_flies_a_whole_run() -> void:
	var home := _station("Home", Vector3.ZERO, 1000)
	var other := _station("Other", Vector3(3000, 0, -3000), 200)
	var r := ObjectRecord.new()
	r.kind = &"ship"
	r.content_id = &"b5:ea_shuttle_cargo"
	var hangar := home.get_component(ShipStorage) as ShipStorage
	hangar.stored().append(r)
	var id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(home.ship_id, "Cargo Flight", id)
	var pilot := home.spawn_crew(Character.pilot_data("Ens Fischer", ea.faction_id, 1, id))
	galaxy.state.air_groups.tag(pilot)
	var run := CargoRun.assign(galaxy, 0, home, pilot, home, other, WATER, 100)
	assert_not_null(run)
	var took := await _until_over(run)
	gut.p("%d s of game time, %s" % [took / 60, run.params])
	assert_eq(run.state, Objective.State.COMPLETED)
	assert_eq(run.params.sold, 100)
	assert_eq(_market(home).stock(WATER), 900)
	assert_eq(_market(other).stock(WATER), 300)
	assert_eq(_market(home).fund().balance, 100_000 + int(run.params.earned))
	assert_eq(hangar.stored().size(), 1, "the shuttle is home")
	assert_eq(galaxy.zones.character_by_pilot_id(id).current_ship, home, "and its pilot")
