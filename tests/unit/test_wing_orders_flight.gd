extends GutTest
## The combat orders of a led wing in flight, slice 6 (#115): real pilots with their own brains and guns
## carry each one out, and come back from it. The rules behind them: test_wing_orders.gd.

const Build := preload("res://tests/unit/build.gd")
const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var wings: LedWings
var system: System
var ef: Faction
var raiders: Faction
var base: Ship
var me: Character
var w: LedWing
var ids: Array[int] = []
var _saved_tick := 0
var _tick := 0
## Ticks to a frame. The pilots' trees count time by frames, so at 10 they fly as in the game and think ten
## times as slowly: 1 where it matters how soon they obey.
var _per_frame := 10


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_tick = 0
	NetworkTime._tick = 0
	galaxy = Build.galaxy(self)
	galaxy.active_galaxy = true
	wings = galaxy.led_wings
	system = Build.system(galaxy, "Here")
	ef = _faction("Earthforce")
	raiders = _faction("Raiders")
	galaxy.factions.set_score(ef, raiders, -30)
	base = Build.station(galaxy, system, "Base", ef, Vector3(0, 0, 40_000))
	galaxy.state.economy.ledger.mint(galaxy.state.economy.treasury(ef), 100_000, "test")
	me = _in_group(Build.player(galaxy, Build.starfury(galaxy, system, ef), "Anna", 1))
	var aboard: Array[Character] = []
	for i in 2:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = Build.STARFURY
		(base.get_component(ShipStorage) as ShipStorage).stored().append(r)
		aboard.append(_in_group(Build.npc(galaxy, base, "Pilot %d" % (i + 1))))
	wings.summon(me)
	w = galaxy.state.led_wings.values()[0]
	ids = w.members.duplicate()
	for i in 2:  # As if they had flown out already.
		var data := aboard[i].serialize()
		aboard[i].free()
		var ship := Build.starfury(galaxy, system, ef, Vector3(250.0 if i == 0 else -250.0, 0, 50))
		var c := ship.spawn_crew(data)
		if c.current_console == null:
			ShipLaunch.helm_console(ship).occupy(c)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _faction(title: String) -> Faction:
	var f := galaxy.factions.create(title, true)
	f.ranks = PackedStringArray(["Crewman", "Lieutenant"])
	f.doctrine = FactionDoctrine.new()
	f.doctrine.intercept_range = 5000.0
	f.doctrine.retreat_when_hull_percent = 0.25
	f.wing_rules = WingRules.new()
	f.wing_rules.pilots = {"Lieutenant": 2} as Dictionary[String, int]
	return f


func _in_group(c: Character) -> Character:
	galaxy.state.air_groups.add(base.ship_id, "Alpha", c.pilot_id)
	galaxy.state.air_groups.tag(c)
	return c


## A Raider fighter at [param at] with nobody aboard: it holds still and takes it.
func _enemy(at: Vector3) -> WeakRef:
	var ship := Build.starfury(galaxy, system, raiders, at)
	ship.name = "Raider %d" % ship.ship_id
	return weakref(ship)


func _ship(id: int) -> Ship:
	return galaxy.zones.character_by_pilot_id(id).current_ship


## Flies until [param done], looking after the wing as the game does; false after [param seconds].
func _fly(seconds: float, done := Callable()) -> bool:
	var until := _tick + roundi(seconds * 60.0)
	while _tick < until:
		NetworkTime._tick = _tick
		await Ticks.run(30, _tick, _per_frame)
		_tick += 30
		system.ship_scanner_check()
		wings.check(0.5)
		if done.is_valid() and done.call():
			return true
	return not done.is_valid()


func _all_near(at: Callable, within: float) -> Callable:
	return func() -> bool: return ids.all(func(id: int) -> bool:
			return _ship(id).global_position.distance_to(at.call()) < within)


func _order(order: LedWings.Order, target: Ship = null) -> void:
	wings.request_order(order, 0, target.ship_id if target else 0)
	gut.p(me.current_ship.comms.reply)


func _leader_at() -> Vector3:
	return me.current_ship.global_position


func test_attack_my_target_kills_that_one_and_then_covers_the_leader() -> void:
	var target := _enemy(Vector3(0, 0, -7000))
	var other := _enemy(Vector3(7000, 0, 0))
	await _fly(1.0)
	_order(LedWings.Order.ATTACK, target.get_ref())
	assert_true(await _fly(150.0, func() -> bool: return target.get_ref() == null), "destroyed")
	gut.p("after %d s" % (_tick / 60))
	assert_true(await _fly(90.0, _all_near(_leader_at, 700.0)), "back beside the leader")
	assert_eq(w.order_of(ids[0]), LedWings.Order.COVER)
	assert_string_contains(me.current_ship.comms.reply, "is gone: your wing covers you")
	var ship: Ship = other.get_ref()
	assert_not_null(ship)
	if ship:
		assert_eq(ship.health, ship.max_health, "7 km from the leader, nobody went for the other")


func test_engage_at_will_kills_what_is_near_and_comes_back() -> void:
	var one := _enemy(Vector3(2000, 0, -3000))
	var two := _enemy(Vector3(-3000, 0, -2000))
	await _fly(1.0)
	_order(LedWings.Order.ENGAGE_AT_WILL)
	assert_true(await _fly(200.0, func() -> bool: return one.get_ref() == null and two.get_ref() == null), "both destroyed")
	assert_true(await _fly(60.0, _all_near(_leader_at, 700.0)), "back beside the leader")
	assert_eq(w.order_of(ids[0]), LedWings.Order.ENGAGE_AT_WILL, "until the next order")


func test_cover_my_target_goes_to_it_and_fights_there() -> void:
	var friend := Build.ship(galaxy, system, &"b5:ea_shuttle_cargo", ef, Vector3(0, 0, -9000))
	await _fly(1.0)
	_order(LedWings.Order.COVER, friend)
	var there := func() -> Vector3: return friend.global_position
	assert_true(await _fly(90.0, _all_near(there, 700.0)), "beside it")
	assert_gt(_ship(ids[0]).global_position.distance_to(_ship(ids[1]).global_position), 100.0, "each in their own place")
	var enemy := _enemy(Vector3(3000, 0, -9000))
	assert_true(await _fly(120.0, func() -> bool: return enemy.get_ref() == null), "destroyed")
	assert_true(await _fly(60.0, _all_near(there, 700.0)), "and back to it")
	assert_eq(friend.health, friend.max_health)


func test_hold_here_guards_the_place_while_the_leader_flies_off() -> void:
	await _fly(1.0)
	_order(LedWings.Order.HOLD_HERE)
	me.current_ship.place(Transform3D(Basis(), Vector3(0, 0, -30_000)))
	var here := func() -> Vector3: return Vector3.ZERO
	await _fly(30.0)
	assert_true((_all_near(here, 500.0)).call(), "they stay")
	var enemy := _enemy(Vector3(4000, 0, 0))
	assert_true(await _fly(120.0, func() -> bool: return enemy.get_ref() == null), "destroyed")
	assert_true(await _fly(60.0, _all_near(here, 500.0)), "and back to the place")
	_order(LedWings.Order.FORM_UP)
	assert_true(await _fly(180.0, _all_near(_leader_at, 700.0)), "called, they come")


func test_form_up_breaks_off_a_fight() -> void:
	_per_frame = 1
	var enemy := _enemy(Vector3(0, 0, -4500))
	await _fly(1.0)
	_order(LedWings.Order.ATTACK, enemy.get_ref())
	assert_true(await _fly(2.0, func() -> bool: return ids.all(func(id: int) -> bool:
			return galaxy.zones.character_by_pilot_id(id).ai_pilot.is_engaging())), "both on their way")
	_order(LedWings.Order.FORM_UP)
	await _fly(2.0)
	for id in ids:
		assert_false(galaxy.zones.character_by_pilot_id(id).ai_pilot.is_engaging())
	assert_true(await _fly(60.0, _all_near(_leader_at, 700.0)))
	assert_not_null(enemy.get_ref())


func test_a_badly_damaged_pilot_goes_home_from_any_order() -> void:
	_per_frame = 1
	var enemy := _enemy(Vector3(0, 0, -6000))
	await _fly(1.0)
	for order: LedWings.Order in [LedWings.Order.ATTACK, LedWings.Order.HOLD_HERE]:
		_order(order, enemy.get_ref() if order == LedWings.Order.ATTACK else null)
		await _fly(2.0)
		var id: int = w.members[0]
		_ship(id).health = int(_ship(id).max_health * 0.2)
		await _fly(4.0)
		assert_does_not_have(w.members, id, LedWings.Order.find_key(order))
		assert_true(galaxy.state.objectives.assigned_to(id).any(
				func(o: Objective) -> bool: return o.type == Objective.Type.DOCK), "told to dock")
		if w.members.is_empty():
			break
