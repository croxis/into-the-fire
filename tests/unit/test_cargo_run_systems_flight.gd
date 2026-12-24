extends GutTest
## NPC freighters, slice 3 (#63): a cargo shuttle, heavier and slower to turn than the
## fighters travel was built with, flown by its pilot's own brain from one system's
## station to another's: out of the bay, through the gate, along the beam with the
## currents on, out by the other gate, and in to dock and sell.

const Ticks := preload("res://tests/unit/ticks.gd")
const WATER := &"b5:water"
const MAX_TICKS := 60 * 60 * 12

var galaxy: Galaxy
var ea: Faction
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.state.world_seed = 1234
	ea = galaxy.factions.create("Earth Alliance", true)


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


func _station(title: String, where: System, stock: int) -> Ship:
	var s: Ship = Content.instantiate(&"b5:ea_trade_station")
	s.ship_id = galaxy.ids.next_ship()
	s.name = title
	where.add_station(s)
	s.place(Transform3D(Basis(), Vector3(6000, 0, 5000)))
	s.faction_id = ea.faction_id
	var market := s.get_component(Market) as Market
	market.open({WATER: 1000} as Dictionary[StringName, int], {WATER: stock} as Dictionary[StringName, int])
	galaxy.state.economy.ledger.mint(market.fund(), 100_000, "test")
	return s


func test_a_shuttle_crosses_to_another_system_docks_and_sells() -> void:
	var here := _system("Here", Vector3(10_000, 2000, -5000))
	var there := _system("There", Vector3(34_000, 2000, 27_000))
	galaxy.zones.add_system(Content.instantiate(Zones.HYPERSPACE))
	NavBeacons.place_all(galaxy)
	var home := _station("Home", here, 1000)
	var other := _station("Other", there, 200)
	var r := ObjectRecord.new()
	r.kind = &"ship"
	r.content_id = &"b5:ea_shuttle_cargo"
	(home.get_component(ShipStorage) as ShipStorage).stored().append(r)
	var id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(home.ship_id, "Cargo Flight", id)
	var pilot := home.spawn_crew(Character.pilot_data("Ens Fischer", ea.faction_id, 1, id))
	galaxy.state.air_groups.tag(pilot)
	var run := CargoRun.assign(galaxy, 0, home, pilot, home, other, WATER, 100)
	assert_not_null(run)
	var tick := 0
	var zones := []
	while run.params.step != CargoRun.Step.HOME and not run.is_closed() and tick < MAX_TICKS:
		NetworkTime._tick = tick
		await Ticks.run(20, tick, 10)
		tick += 20
		var now := galaxy.zones.character_by_pilot_id(id)
		var zone := String(System.find_for(now.current_ship).name) if now and now.current_ship else ""
		if zone and (zones.is_empty() or zones.back() != zone):
			zones.append(zone)
	gut.p("%d s of game time, %s" % [tick / 60, run.params])
	assert_eq(zones.size(), 3, str(zones))
	assert_eq(run.params.sold, 100)
	assert_eq((other.get_component(Market) as Market).stock(WATER), 300)
	assert_eq(galaxy.zones.character_by_pilot_id(id).current_ship, other)
