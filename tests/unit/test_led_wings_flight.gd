extends GutTest
## A summoned wing in flight (#113): out of the base, beside its leader through a gate and
## hyperspace to another star system, then sent home from there, everyone by their own brains.
## The leader is a player whose ship the AI flies, so what the wing follows is what a player's
## ship does. Rules: test_led_wings.gd.

const Build := preload("res://tests/unit/build.gd")
const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var wings: LedWings
var ef: Faction
var here: System
var there: System
var base: Ship
var me_id := 0
var _saved_tick := 0
var _tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_tick = 0
	NetworkTime._tick = 0
	galaxy = Build.galaxy(self)
	galaxy.active_galaxy = true
	galaxy.state.world_seed = 1234
	wings = galaxy.led_wings
	ef = galaxy.factions.create("Earthforce", true)
	ef.ranks = PackedStringArray(["Crewman", "Lieutenant", "Commander"])
	ef.doctrine = FactionDoctrine.new()
	ef.wing_rules = WingRules.new()
	ef.wing_rules.pilots = {"Lieutenant": 3, "Commander": 9} as Dictionary[String, int]
	here = Build.system(galaxy, "Here", Vector3(10_000, 2000, -5000), true)
	there = Build.system(galaxy, "There", Vector3(34_000, 2000, 27_000), true)
	galaxy.zones.add_system(Content.instantiate(Zones.HYPERSPACE))
	NavBeacons.place_all(galaxy)
	base = Build.station(galaxy, here, "Base", ef, Vector3(6000, 0, 5000))
	galaxy.state.economy.ledger.mint(galaxy.state.economy.treasury(ef), 100_000, "test")


func after_each() -> void:
	NetworkTime._tick = _saved_tick


## The base's pilots and fighters, [param count] of each.
func _man_the_base(count: int) -> void:
	for i in count:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = Build.STARFURY
		(base.get_component(ShipStorage) as ShipStorage).stored().append(r)
		var c := Build.npc(galaxy, base, "Pilot %d" % i)
		galaxy.state.air_groups.add(base.ship_id, "Alpha", c.pilot_id)
		galaxy.state.air_groups.tag(c)


func _leader(rank: int) -> void:
	var c := Build.player(galaxy, Build.starfury(galaxy, here, ef, Vector3(6000, 0, 13_000)), "Anna", rank)
	galaxy.state.air_groups.add(base.ship_id, "Alpha", c.pilot_id)
	galaxy.state.air_groups.tag(c)
	me_id = c.pilot_id


func _who(id: int) -> Character:
	return galaxy.zones.character_by_pilot_id(id)


func _zone(id: int) -> String:
	var c := _who(id)
	return String(System.find_for(c.current_ship).name) if c and c.current_ship else ""


## Flies [param seconds], looking after the wing as the game does.
func _fly(seconds: float) -> void:
	var until := _tick + roundi(seconds * 60.0)
	while _tick < until:
		NetworkTime._tick = _tick
		await Ticks.run(30, _tick, 10)
		_tick += 30
		wings.check(0.5)


## The wing out and beside its leader, who then travels There; back once all are there. The
## nearest two of them came to each other on the way, m.
func _go_there(ids: Array[int]) -> float:
	while _tick < 60 * 240 and ids.any(func(id: int) -> bool: return _who(id).current_ship.is_station \
			or _who(id).current_ship.global_position.distance_to(_who(me_id).current_ship.global_position) > 1500.0):
		await _fly(1.0)
	gut.p("%d beside the leader after %d s" % [ids.size(), _tick / 60])
	var me := _who(me_id)
	galaxy.state.objectives.assign(Objective.Type.TRAVEL, 0, me_id, ef.faction_id, {"destination": "There"}, "Go")
	me.set_ai_flies(true)
	var nearest := INF
	var zones := {}
	while _tick < 60 * 60 * 25 and not (_zone(me_id) == "There" and ids.all(func(id: int) -> bool: return _zone(id) == "There")):
		await _fly(1.0)
		var ships: Array[Ship] = []
		for id: int in [me_id] + ids:
			if _who(id) and _who(id).current_ship:
				ships.append(_who(id).current_ship)
				if not _zone(id) in zones.get_or_add(id, []):
					zones[id].append(_zone(id))
		for a in ships.size():
			for b in a:
				if System.find_for(ships[a]) == System.find_for(ships[b]):
					nearest = minf(nearest, ships[a].global_position.distance_to(ships[b].global_position))
	gut.p("there after %d s, nearest %.0f m, %s" % [_tick / 60, nearest, zones])
	return nearest


func test_one_told_to_hold_stays_behind_and_comes_after_when_called() -> void:
	_man_the_base(1)
	_leader(1)
	wings.request_summon()
	var id: int = (galaxy.state.led_wings.values()[0] as LedWing).members[0]
	while _tick < 60 * 240 and _who(id).current_ship.is_station:
		await _fly(1.0)
	wings.request_order(LedWings.Order.HOLD_HERE, 0)
	var spot := _who(me_id).current_ship.global_position
	await _go_there([] as Array[int])
	assert_eq(_zone(me_id), "There")
	assert_eq(_zone(id), "Here")
	assert_lt(_who(id).current_ship.global_position.distance_to(spot), 4000.0, "at the station it holds by")
	wings.request_order(LedWings.Order.FORM_UP, 0)
	var until := _tick + 60 * 60 * 25
	while _tick < until and not (_zone(id) == "There" \
			and _who(id).current_ship.global_position.distance_to(_who(me_id).current_ship.global_position) < 1000.0):
		await _fly(1.0)
	gut.p("beside the leader after %d s" % [_tick / 60])
	assert_eq(_zone(id), "There")
	assert_not_null(wings.led_by(me_id))


func test_a_wing_goes_through_a_gate_with_its_leader_and_home_again() -> void:
	_man_the_base(3)
	_leader(1)
	wings.request_summon()
	var w: LedWing = galaxy.state.led_wings.values()[0]
	var ids := w.members.duplicate()
	assert_eq(ids.size(), 3)
	assert_gt(await _go_there(ids), 60.0, "nobody came close to another")
	assert_eq(w.members.size(), 3, "nobody dropped out")
	for id in ids:
		assert_eq(_zone(id), "There")
	wings.request_order(LedWings.Order.RETURN_TO_BASE, 0)
	while _tick < 60 * 60 * 50 and not ids.all(func(id: int) -> bool: return _who(id).current_ship == base):
		await _fly(1.0)
	gut.p("home after %d s" % [_tick / 60])
	for id in ids:
		assert_eq(_who(id).current_ship, base)
	assert_eq((base.get_component(ShipStorage) as ShipStorage).stored().size(), 3, "their fighters are back in the hangar")
	assert_eq(EscortDuty.pilots_for(galaxy, base, 9, false).size(), 3, "and they are free again")
