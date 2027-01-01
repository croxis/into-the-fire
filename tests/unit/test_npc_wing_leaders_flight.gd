extends GutTest
## NPC wing leaders flown (#117): with nobody playing, a wing commander takes a patrol and an escort by
## itself, sees to a Raider on the way, and brings its wing home. All by their own brains.
## Rules: test_npc_wing_leaders.gd.

const Build := preload("res://tests/unit/build.gd")
const Ticks := preload("res://tests/unit/ticks.gd")
const SHUTTLE := &"b5:ea_shuttle_cargo"
const WATER := &"b5:water"

var galaxy: Galaxy
var wings: LedWings
var missions: WingMissions
var ef: Faction
var raiders: Faction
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
	raiders = galaxy.factions.create("Raiders", true)
	galaxy.factions.set_score(ef, raiders, -30)
	here = Build.system(galaxy, "Here")
	base = Build.station(galaxy, here, "Base", ef)
	galaxy.state.economy.ledger.mint(galaxy.state.economy.treasury(ef), 100_000, "test")
	ef.contact_memory[999] = {"system": "Here"}  # No commander is here to forget it.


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
		galaxy.state.air_groups.add(base.ship_id, "Alpha", c.pilot_id)
		galaxy.state.air_groups.tag(c)
		out.append(c.pilot_id)
	return out


## Three pilots and a wing commander, with fighters for all: their IDs, the commander's last.
func _wing_aboard() -> Array[int]:
	_stock(Build.STARFURY, 4)
	var ids := _crew(4)
	_who(ids[3]).rank = 1
	_who(ids[3]).wing_commander = true
	return ids


func _who(id: int) -> Character:
	return galaxy.zones.character_by_pilot_id(id)


func _fly(seconds: float, per_frame := 10) -> void:
	var until := _tick + roundi(seconds * 60.0)
	while _tick < until:
		NetworkTime._tick = _tick
		await Ticks.run(30, _tick, per_frame)
		_tick += 30
		wings.check(0.5)


func _wait_home(ids: Array[int], seconds: int) -> void:
	var until := _tick + 60 * seconds
	while _tick < until and not ids.all(func(id: int) -> bool: return _who(id).current_ship == base):
		await _fly(1.0)
	for id in ids:
		assert_eq(_who(id).current_ship, base, "home")


func test_a_patrol_by_itself_with_a_raider_on_the_way() -> void:
	var ids := _wing_aboard()
	var mission := WingMissions.offer_patrol(galaxy, base, 4)
	while _tick < 60 * 120 and not mission.params.has("started"):
		await _fly(1.0)
	assert_gt(_tick, 25 * 60, "left to the players first")
	var w := missions.wing_on(mission)
	assert_eq(w.leader_pilot_id, ids[3])
	await _fly(30.0)
	assert_eq(w.order_of(0), LedWings.Order.FORM_UP)
	var at := _who(ids[3]).current_ship.global_position
	var raider := Build.starfury(galaxy, here, raiders, at + (at - base.global_position).normalized() * 4000.0)
	raider.spawn_crew(Character.pilot_data("Raider", raiders.faction_id, 1, galaxy.ids.next_pilot()))
	var attacked := false
	while is_instance_valid(raider) and not raider.is_queued_for_deletion() and not mission.is_closed():
		await _fly(0.5, 2)
		attacked = attacked or w.order_of(0) == LedWings.Order.ATTACK
	assert_true(attacked)
	assert_false(mission.is_closed(), "the Raider was shot down before the patrol was over")
	while not mission.is_closed() and _tick < 60 * 500:
		await _fly(1.0)
	assert_eq(mission.state, Objective.State.COMPLETED)
	await _wait_home(ids, 300)


func test_an_escort_by_itself() -> void:
	var other := Build.station(galaxy, here, "Other", ef, Vector3(0, 0, -16_000))
	for s: Ship in [base, other]:
		var market := s.get_component(Market) as Market
		market.open({WATER: 1000} as Dictionary[StringName, int],
				{WATER: 1000 if s == base else 200} as Dictionary[StringName, int])
		galaxy.state.economy.ledger.mint(market.fund(), 100_000, "test")
	_stock(SHUTTLE, 1)
	var trader := _crew(1)[0]
	assert_not_null(CargoRun.assign(galaxy, 0, base, _who(trader), base, other, WATER, 100))
	while _tick < 60 * 60 and _who(trader).current_ship.is_station:
		await _fly(1.0)
	var ids := _wing_aboard()
	WingMissions.keep_offered(galaxy, base)
	var mission: Objective = galaxy.state.objectives.all().filter(
			func(o: Objective) -> bool: return WingMissions.is_kind(o, WingMissions.ESCORT))[0]
	var nearest := INF
	while not mission.is_closed() and _tick < 60 * 600:
		await _fly(1.0)
		var ship := EscortDuty.ship_anywhere(galaxy, mission.params.charge_id)
		if ship and mission.params.has("started") and not mission.is_closed():
			nearest = minf(nearest, ids.map(func(id: int) -> float:
					return _who(id).current_ship.global_position.distance_to(ship.global_position)).max())
	gut.p("docked after %d s, the furthest of the four %.0f m off at the nearest" % [_tick / 60, nearest])
	assert_eq(mission.state, Objective.State.COMPLETED)
	assert_lt(nearest, 1500.0)
	await _wait_home(ids, 400)
