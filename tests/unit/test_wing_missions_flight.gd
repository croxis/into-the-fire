extends GutTest
## Wing missions in flight (#116): once their player is shot down, NPCs with their own brains fly the patrol
## to its end and bring the cargo ship in, then go home. Rules: test_wing_missions.gd.

const Build := preload("res://tests/unit/build.gd")
const Ticks := preload("res://tests/unit/ticks.gd")
const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"

var galaxy: Galaxy
var wings: LedWings
var missions: WingMissions
var ef: Faction
var here: System
var base: Ship
var _saved_tick := 0
var _tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_tick = 0
	NetworkTime._tick = 0
	galaxy = Build.galaxy(self)
	galaxy.active_galaxy = true
	wings = galaxy.led_wings
	missions = wings.missions
	ef = galaxy.factions.create("Earthforce", true)
	ef.ranks = PackedStringArray(["Crewman", "Lieutenant"])
	ef.doctrine = FactionDoctrine.new()
	ef.doctrine.patrol_radius = 8000.0
	ef.wing_rules = WingRules.new()
	ef.wing_rules.pilots = {"Lieutenant": 3} as Dictionary[String, int]
	ef.wing_rules.mission_pilots = 3
	here = Build.system(galaxy, "Here")
	base = Build.station(galaxy, here, "Base", ef)
	galaxy.state.economy.ledger.mint(galaxy.state.economy.treasury(ef), 100_000, "test")


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _stock(id: StringName, count: int) -> void:
	for i in count:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = id
		(base.get_component(ShipStorage) as ShipStorage).stored().append(r)


func _crew(count: int) -> Array[int]:
	var out: Array[int] = []
	for i in count:
		var c := Build.npc(galaxy, base, "Pilot %d" % galaxy.ids.next_pilot())
		_based(c)
		out.append(c.pilot_id)
	return out


func _based(c: Character) -> void:
	galaxy.state.air_groups.add(base.ship_id, "Alpha", c.pilot_id)
	galaxy.state.air_groups.tag(c)


func _leader() -> Character:
	var c := Build.player(galaxy, Build.starfury(galaxy, here, ef, Vector3(0, 0, 6000)), "Anna", 1)
	_based(c)
	return c


func _who(id: int) -> Character:
	return galaxy.zones.character_by_pilot_id(id)


func _at(id: int) -> Vector3:
	return _who(id).current_ship.global_position


func _fly(seconds: float) -> void:
	var until := _tick + roundi(seconds * 60.0)
	while _tick < until:
		NetworkTime._tick = _tick
		await Ticks.run(30, _tick, 10)
		_tick += 30
		wings.check(0.5)


## Flies until all of [param ids] are out, 200 s at most.
func _launch(ids: Array[int]) -> void:
	while _tick < 60 * 200 and ids.any(func(id: int) -> bool: return _who(id).current_ship.is_station):
		await _fly(1.0)
	for id in ids:
		assert_false(_who(id).current_ship.is_station, "out")


func _wait_home(ids: Array[int], seconds: int) -> void:
	var until := _tick + 60 * seconds
	while _tick < until and not ids.all(func(id: int) -> bool: return _who(id).current_ship == base):
		await _fly(1.0)
	for id in ids:
		assert_eq(_who(id).current_ship, base, "home")


func test_an_npc_leads_the_patrol_round_its_route_and_all_go_home() -> void:
	_stock(Build.STARFURY, 3)
	var ids := _crew(3)
	var me := _leader()
	var mission := WingMissions.offer_patrol(galaxy, base, 6)
	assert_eq(missions.take(me, mission), "")
	var w := missions.wing_on(mission)
	await _launch(ids)
	me.current_ship.health = 0
	var lead := w.leader_pilot_id
	assert_has(ids, lead)
	var route: Array = mission.params.route
	var reached := {}
	var beside := 0
	var looks := 0
	while not mission.is_closed() and _tick < 60 * 500:
		await _fly(1.0)
		if mission.is_closed():
			break
		var local := PatrolRoute.anchor_frame(base).affine_inverse() * _at(lead)
		for i in route.size():
			if local.distance_to(route[i]) < 1500.0:
				reached[i] = true
		looks += 1
		beside += int(ids.all(func(id: int) -> bool: return _at(id).distance_to(_at(lead)) < 1500.0))
	gut.p("%d of %d waypoints, together %d of %d looks" % [reached.size(), route.size(), beside, looks])
	assert_eq(mission.state, Objective.State.COMPLETED)
	assert_gt(reached.size(), 1)
	assert_gt(float(beside) / looks, 0.5)
	await _wait_home(ids, 300)


func test_npcs_bring_the_cargo_ship_in_without_their_player() -> void:
	var other := Build.station(galaxy, here, "Other", ef, Vector3(0, 0, -16_000))
	for s: Ship in [base, other]:
		var market := s.get_component(Market) as Market
		market.open({WATER: 1000} as Dictionary[StringName, int],
				{WATER: 1000 if s == base else 200} as Dictionary[StringName, int])
		galaxy.state.economy.ledger.mint(market.fund(), 100_000, "test")
	_stock(SHUTTLE, 1)
	var trader := _crew(1)[0]
	var run := CargoRun.assign(galaxy, 0, base, _who(trader), base, other, WATER, 100)
	assert_not_null(run)
	while _tick < 60 * 60 and _who(trader).current_ship.is_station:
		await _fly(1.0)
	_stock(Build.STARFURY, 2)
	var ids := _crew(2)
	WingMissions.keep_offered(galaxy, base)
	var mission: Objective = galaxy.state.objectives.all().filter(
			func(o: Objective) -> bool: return WingMissions.is_kind(o, WingMissions.ESCORT))[0]
	var me := _leader()
	assert_eq(missions.take(me, mission), "")
	await _launch(ids)
	me.current_ship.health = 0
	assert_false(mission.is_closed())
	var nearest := INF
	while not mission.is_closed() and _tick < 60 * 600:
		await _fly(1.0)
		var ship := EscortDuty.ship_anywhere(galaxy, mission.params.charge_id)
		if ship and not mission.is_closed():
			nearest = minf(nearest, maxf(_at(ids[0]).distance_to(ship.global_position), _at(ids[1]).distance_to(ship.global_position)))
	gut.p("docked after %d s, the further of the two %.0f m off at the nearest" % [_tick / 60, nearest])
	assert_eq(mission.state, Objective.State.COMPLETED)
	assert_lt(nearest, 1000.0)
	await _wait_home(ids, 400)
