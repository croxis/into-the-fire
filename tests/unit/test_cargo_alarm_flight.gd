extends GutTest
## A threatened cargo shuttle flown by its pilot's own brain (#75): it turns from its way
## to the other station, hurries to the nearest shelter, docks there without touching
## it, stays in while the threat is seen near, and then sets off again with its goods.

const Ticks := preload("res://tests/unit/ticks.gd")
const WATER := &"b5:water"
const SHUTTLE := &"b5:ea_shuttle_cargo"

var galaxy: Galaxy
var system: System
var ea: Faction
var _saved_tick := 0
var _tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_tick = 0
	NetworkTime._tick = 0
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.state.world_seed = 1234
	ea = galaxy.factions.create("Earth Alliance", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _station(title: String, at: Vector3, stock: int) -> Ship:
	var s: Ship = Content.instantiate(&"b5:ea_trade_station")
	s.ship_id = galaxy.ids.next_ship()
	s.name = title
	system.add_station(s)
	s.place(Transform3D(Basis(), at))
	s.faction_id = ea.faction_id
	var market := s.get_component(Market) as Market
	market.open({WATER: 1000} as Dictionary[StringName, int], {WATER: stock} as Dictionary[StringName, int])
	galaxy.state.economy.ledger.mint(market.fund(), 100_000, "test")
	return s


func _fly(seconds: float) -> void:
	var until := _tick + roundi(seconds * 60.0)
	while _tick < until:
		NetworkTime._tick = _tick
		await Ticks.run(20, _tick, 4)
		_tick += 20


func test_it_hurries_to_shelter_waits_and_goes_on() -> void:
	var home := _station("Home", Vector3.ZERO, 1000)
	var other := _station("Other", Vector3(0, 0, -45_000), 200)
	var r := ObjectRecord.new()
	r.kind = &"ship"
	r.content_id = SHUTTLE
	(home.get_component(ShipStorage) as ShipStorage).stored().append(r)
	var id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(home.ship_id, "Cargo Flight", id)
	var pilot := home.spawn_crew(Character.pilot_data("Fischer", ea.faction_id, 1, id))
	galaxy.state.air_groups.tag(pilot)
	var run := CargoRun.assign(galaxy, 0, home, pilot, home, other, WATER, 100)
	while _tick < 60 * 60 and galaxy.zones.character_by_pilot_id(id).current_ship == home:
		await _fly(1.0)
	var shuttle := galaxy.zones.character_by_pilot_id(id).current_ship
	shuttle.place(Transform3D(Basis(), Vector3(0, 2000, -11_000)))
	shuttle.linear_velocity = Vector3(0, 0, -250)
	await _fly(3.0)
	var raiders := galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(raiders, ea, -30)
	var raider: Ship = Content.instantiate(&"b5:raider_fighter")  # Nobody aboard: it only has to be seen.
	raider.ship_id = galaxy.ids.next_ship()
	system.add_ship(raider)
	raider.faction_id = raiders.faction_id
	raider.place(Transform3D(Basis(), shuttle.global_position + Vector3(0, 0, -8000)))
	for i in 5:  # Until the sensors' next sweep.
		await _fly(1.0)
	assert_true(CargoAlarm.is_running(run))
	assert_eq(CargoRun.destination(galaxy, run), home)
	var fastest := 0.0
	var began := _tick
	while _tick < began + 60 * 60 * 6 and is_instance_valid(shuttle) and not shuttle.is_queued_for_deletion():
		fastest = maxf(fastest, shuttle.linear_velocity.length())
		assert_eq(shuttle.health, shuttle.max_health, "never bumps anything")
		raider.place(Transform3D(Basis(), shuttle.global_position + Vector3(0, 0, -7000)))  # Hard on its heels.
		await _fly(1.0)
	gut.p("docked after %d s, at most %d m/s" % [(_tick - began) / 60, fastest])
	var aboard := galaxy.zones.character_by_pilot_id(id)
	assert_eq(aboard.current_ship, home, "docked at its shelter")
	assert_gt(fastest, 270.0, "it hurried")
	raider.place(Transform3D(Basis(), Vector3(0, 2500, 0)))  # Where the station sees it, engines off.
	await _fly(20.0)
	assert_true(CargoAlarm.is_running(run))
	assert_eq(galaxy.zones.character_by_pilot_id(id).current_ship, home, "stays in while they are near")
	raider.free()
	began = _tick
	while _tick < began + 60 * 60 * 4 and galaxy.zones.character_by_pilot_id(id).current_ship == home:
		await _fly(1.0)
	shuttle = galaxy.zones.character_by_pilot_id(id).current_ship
	assert_ne(shuttle, home, "off again")
	assert_eq(CargoRun.destination(galaxy, run), other)
	assert_eq(shuttle.cargo.units(WATER), 100, "with its goods")
