extends GutTest
## Escorts, steps 1 and 2 (#67, #68): the long flights. Keeping places beside a ship
## under way and turning back, fighting beside it and forming up again, and a cargo run escorted there and back by pilots with their own
## brains. The order's rules are in test_escort.gd.

const Ticks := preload("res://tests/unit/ticks.gd")
const FIGHTER := &"b5:aurora_starfury"
const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"
const FAST := 10

var galaxy: Galaxy
var system: System
var ea: Faction
var home: Ship
var other: Ship
var _saved_tick := 0
var _tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_tick = 0
	NetworkTime._tick = 0
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	ea = galaxy.factions.create("Earth Alliance", true)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Here"
	galaxy.zones.add_system(system)
	home = _station("Home", Vector3.ZERO)
	other = _station("Other", Vector3(0, 0, -16000))


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _station(title: String, at: Vector3) -> Ship:
	var s: Ship = Content.instantiate(&"b5:ea_trade_station")
	s.ship_id = galaxy.ids.next_ship()
	s.name = title
	system.add_station(s)
	s.place(Transform3D(Basis(), at))
	s.faction_id = ea.faction_id
	return s


func _stock(station: Ship, id: StringName, count: int) -> void:
	for i in count:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = id
		_hangar(station).stored().append(r)


func _hangar(s: Ship) -> ShipStorage:
	return s.get_component(ShipStorage) as ShipStorage


## A pilot of [param station]'s air group aboard it.
func _crew(station: Ship, who: String) -> Character:
	var id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(station.ship_id, "Wing", id)
	var c := station.spawn_crew(Character.pilot_data(who, ea.faction_id, 1, id))
	galaxy.state.air_groups.tag(c)
	return c


## An NPC of Home's air group at the helm of a new ship out at [param at].
func _flying(id: StringName, at: Vector3, who := "Pilot") -> Character:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	ship.name = who + "'s ship"
	ship.faction_id = ea.faction_id
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	var pilot_id := galaxy.ids.next_pilot()
	galaxy.state.air_groups.add(home.ship_id, "Wing", pilot_id)
	var pilot := ship.spawn_crew(Character.pilot_data(who, ea.faction_id, 1, pilot_id))
	galaxy.state.air_groups.tag(pilot)
	ShipLaunch.helm_console(ship).occupy(pilot)
	return pilot


func _who(id: int) -> Character:
	return galaxy.zones.character_by_pilot_id(id)


## Runs [param seconds] of game time, [param each] (if any) every third of a second.
func _fly(seconds: float, each := Callable()) -> void:
	var until := _tick + roundi(seconds * 60.0)
	while _tick < until:
		NetworkTime._tick = _tick
		await Ticks.run(20, _tick, FAST)
		_tick += 20
		if each.is_valid():
			each.call()


func test_escorts_keep_their_places_beside_a_moving_ship() -> void:
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var pilots: Array[Character] = [_flying(FIGHTER, Vector3(20900, 0, 500), "A"), _flying(FIGHTER, Vector3(20900, 0, 900), "B")]
	var charge := lead.current_ship
	lead.ai_pilot.fly_to(Vector3(20000, 0, -60000))
	for i in 2:
		pilots[i].ai_pilot.escort(charge, i)
		assert_eq(pilots[i].ai_pilot.escorting(), charge)
	var nearest := [INF]
	var look := func() -> void:
		for p in pilots:
			nearest[0] = minf(nearest[0], p.current_ship.global_position.distance_to(charge.global_position))
		nearest[0] = minf(nearest[0], pilots[0].current_ship.global_position.distance_to(pilots[1].current_ship.global_position))
	await _fly(90.0, look)
	assert_gt(charge.linear_velocity.length(), 200.0, "it is under way")
	for p in pilots:
		assert_lt(p.current_ship.global_position.distance_to(p.ai_pilot.formation_place(p.current_ship)), 60.0, p.name + " in place")
	# It turns back: the formation swings round with it, slowly, and nobody hits anybody.
	lead.ai_pilot.fly_to(Vector3(20000, 0, 20000))
	await _fly(120.0, look)
	assert_gt(charge.linear_velocity.z, 200.0, "on its way back")
	for p in pilots:
		assert_lt(p.current_ship.global_position.distance_to(p.ai_pilot.formation_place(p.current_ship)), 60.0, p.name + " in place again")
	assert_gt(nearest[0], 100.0, "never close to each other or the charge")


func test_escorts_fight_beside_the_charge_and_form_up_again() -> void:
	ea.doctrine = FactionDoctrine.new()
	ea.doctrine.intercept_range = 20000.0
	var lead := _flying(SHUTTLE, Vector3(20000, 0, 0), "Lead")
	var charge := lead.current_ship
	var pilots: Array[Character] = [_flying(FIGHTER, Vector3(20250, 0, 50), "A"), _flying(FIGHTER, Vector3(19750, 0, 50), "B")]
	var order := EscortDuty.post(galaxy, 0, home, charge, pilots)
	for brain: BTPlayer in lead.find_children("*", "BTPlayer", true, false):
		brain.active = false  # On no cargo run, it would join the fight.
	lead.ai_pilot.fly_to(Vector3(20000, 0, -90000))
	var raiders := galaxy.factions.create("Raiders")
	galaxy.factions.set_score(raiders, ea, -30)
	var hostile: Ship = Content.instantiate(FIGHTER)
	hostile.ship_id = galaxy.ids.next_ship()
	hostile.faction_id = raiders.faction_id
	system.add_ship(hostile)
	hostile.place(Transform3D(Basis(), Vector3(22000, 0, -9000)))
	var full := hostile.health
	var target: WeakRef = weakref(hostile)  # A lambda can't hold it once it is destroyed.
	var seen := {"fought": 0, "hit": false, "furthest": 0.0}
	await _fly(180.0, func() -> void:
		var left: Ship = target.get_ref()
		seen.hit = seen.hit or left == null or left.health < full
		for p in pilots:
			if p.ai_pilot.engaged_target():
				seen.fought += 1
			seen.furthest = maxf(seen.furthest, p.current_ship.global_position.distance_to(charge.global_position)))
	gut.p("%d looks fighting, %.0f m from the charge at most" % [seen.fought, seen.furthest])
	assert_gt(seen.fought, 5, "they fought")
	assert_true(seen.hit, "and hit it")
	assert_lt(seen.furthest, EscortDuty.LEASH + 1500.0, "never drawn away")
	assert_eq(order.claims.size(), 2)
	for p in pilots:
		assert_lt(p.current_ship.global_position.distance_to(p.ai_pilot.formation_place(p.current_ship)), 60.0, p.name + " back in place")


func test_two_fighters_escort_a_cargo_run_there_and_back() -> void:
	for s: Ship in [home, other]:
		var market := s.get_component(Market) as Market
		market.open({WATER: 1000} as Dictionary[StringName, int],
				{WATER: 1000 if s == home else 200} as Dictionary[StringName, int])
		galaxy.state.economy.ledger.mint(market.fund(), 100_000, "test")
	_stock(home, SHUTTLE, 1)
	var trader := _crew(home, "Trader")
	var run := CargoRun.assign(galaxy, 0, home, trader, home, other, WATER, 100)
	var trader_id := trader.pilot_id
	for i in 60:
		await _fly(1.0)
		if not _who(trader_id).current_ship.is_station:
			break
	_stock(home, FIGHTER, 2)
	var ids: Array[int] = [_crew(home, "One").pilot_id, _crew(home, "Two").pilot_id]
	var order := EscortDuty.post(galaxy, 0, home, _who(trader_id).current_ship, EscortDuty.pilots_for(galaxy, home, 2, false))
	assert_eq(order.claims.size(), 2)
	var beside := [0]
	var hull_lost := [false]
	var fewest := [2]  # Fewest on the escort while it lasted: one shot down leaves it.
	var look := func() -> void:
		var charge := EscortDuty.charge_of(galaxy, order)
		if not order.is_closed():
			fewest[0] = mini(fewest[0], order.claims.size())
		for id in ids:
			var ship := _who(id).current_ship
			hull_lost[0] = hull_lost[0] or (not ship.is_station and ship.health < ship.max_health)
			if charge and not ship.is_station and ship.global_position.distance_to(charge.global_position) < 300.0:
				beside[0] += 1
	while _tick < 60 * 60 * 15 and not (order.is_closed() and ids.all(func(id: int) -> bool: return _who(id).current_ship == home)):
		await _fly(1.0, look)
	gut.p("%d s of game time, %d looks beside it" % [_tick / 60, beside[0]])
	assert_eq(run.state, Objective.State.COMPLETED)
	assert_eq(order.state, Objective.State.COMPLETED)
	assert_gt(beside[0], 40, "they flew beside it")
	assert_false(hull_lost[0], "and hit nothing")
	assert_eq(fewest[0], 2, "neither was lost on the way")
	for id in ids:
		assert_eq(_who(id).current_ship, home, "home")
