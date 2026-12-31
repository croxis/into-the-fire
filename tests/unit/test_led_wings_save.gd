extends GutTest
## A summoned wing over a restart (#113; owner, 2026-12-31): it goes on, with the same pilots
## and the same time to the next wages. The Testbox's own Babylon 5 and its reserve pilots.

const Build := preload("res://tests/unit/build.gd")

var store: SaveStore
var galaxies: Array[Galaxy] = []


func before_each() -> void:
	store = SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	NetworkTime._tick = 0


func after_each() -> void:
	for galaxy in galaxies:
		if is_instance_valid(galaxy):
			galaxy.saver.store = null  # Not saved again as it is freed, after the store closes.
	galaxies.clear()
	store.close()
	NetworkTime._tick = 0  # WorldClock moved the game's clock; tests share it.


func _galaxy() -> Galaxy:
	var galaxy := Build.galaxy(self)
	galaxies.append(galaxy)
	return galaxy


func _world() -> Galaxy:
	var galaxy := _galaxy()
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())
	galaxy.saver.store = store
	return galaxy


## Saves [param galaxy], stops it, and boots the save.
func _restart(galaxy: Galaxy, tick: int) -> Galaxy:
	NetworkTime._tick = tick
	assert_eq(galaxy.saver.save_now(), OK)
	assert_eq(store.flush(), OK)
	galaxy.saver.store = null
	remove_child(galaxy)
	galaxy.free()
	var back := _galaxy()
	assert_true(back.continue_world(WorldSave.load_from(store)))
	back.saver.store = store
	return back


func _base(galaxy: Galaxy) -> Ship:
	return galaxy.zones.system_for_content(&"b5:ran").get_node("ships/Babylon 5") as Ship


## A Lieutenant of Babylon 5 in its ready room, who has just summoned a wing, one of it out flying.
func _summoned(galaxy: Galaxy) -> LedWing:
	var base := _base(galaxy)
	var me := Build.player(galaxy, base, "Anna")
	galaxy.state.air_groups.add(base.ship_id, "Alpha Wing", me.pilot_id)
	galaxy.state.air_groups.tag(me)
	assert_true(galaxy.merit.set_rank(me, "Lieutenant"))
	if me.current_console:
		me.current_console.vacate(me)
	base.ready_room().occupy(me)
	assert_string_contains(galaxy.led_wings.summon(me), "3 pilots")
	var w: LedWing = galaxy.state.led_wings.values()[0]
	assert_eq(ShipLaunch.launch(base, galaxy.zones.character_by_pilot_id(w.members[0]), galaxy.ids), "")
	return w


func _treasury(galaxy: Galaxy) -> int:
	return galaxy.state.economy.treasury(galaxy.factions.find_by_name("Babylon 5")).balance


func test_the_wing_goes_on_and_nobody_is_paid_twice() -> void:
	var galaxy := _world()
	var w := _summoned(galaxy)
	galaxy.led_wings.check(0.5)  # The one out has its first wages.
	galaxy.led_wings.check(99.5)
	var members := w.members.duplicate()
	var had := _treasury(galaxy)
	var back := _restart(galaxy, 600)
	assert_eq(_treasury(back), had)
	assert_eq(back.state.led_wings.size(), 1)
	var kept: LedWing = back.state.led_wings.values()[0]
	assert_eq(kept.members, members)
	assert_eq(kept.seconds_to_pay, 200.5)
	assert_eq(kept.leader_away_seconds, 100.0, "in the ready room, and still not back")
	var order := back.led_wings.order_of(kept)
	assert_eq(order.claims, members)
	assert_eq(EscortDuty.waits_at(back, order), _base(back))
	back.zones.character_by_pilot_id(kept.leader_pilot_id).player_connected = true
	back.led_wings.check(10.0)
	assert_eq(_treasury(back), had, "not due yet")
	kept.leader_away_seconds = -1000.0  # Somebody who stays: only the wages matter here.
	back.led_wings.check(191.0)
	assert_eq(_treasury(back), had - 100, "the one out; the two aboard not yet")
	assert_gt(back.ids.next_led_wing(), kept.id, "IDs go on")


func test_what_each_was_told_goes_on() -> void:
	# A player told to go home read "Form up" again after a restart, before slice 6.
	var galaxy := _world()
	var w := _summoned(galaxy)
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var out := galaxy.zones.character_by_pilot_id(w.members[0]).current_ship
	w.members.append(4242)
	w.tell(0, WingOrder.of(LedWings.Order.ENGAGE_AT_WILL))
	w.tell(w.members[0], WingOrder.about(LedWings.Order.COVER, out, ran))
	w.tell(w.members[1], WingOrder.hold_at(out, ran, _base(galaxy)))
	w.tell(4242, WingOrder.of(LedWings.Order.RETURN_TO_BASE))
	var spot := w.given_to(w.members[1])
	var back := _restart(galaxy, 600)
	var kept: LedWing = back.state.led_wings.values()[0]
	assert_eq(kept.orders.size(), 4)
	assert_eq(kept.order_of(4242), LedWings.Order.RETURN_TO_BASE)
	assert_eq(kept.order_of(w.members[2]), LedWings.Order.ENGAGE_AT_WILL, "the whole wing's")
	assert_eq(kept.given_to(w.members[0]).kind, LedWings.Order.COVER)
	assert_eq(kept.given_to(w.members[0]).target_id, w.given_to(w.members[0]).target_id)
	assert_false(kept.given_to(w.members[0]).seen, "until the server has looked")
	var held := kept.given_to(w.members[1])
	assert_eq(held.kind, LedWings.Order.HOLD_HERE)
	assert_eq([held.system, held.body, held.target_id], [spot.system, spot.body, spot.target_id])
	assert_almost_eq(held.place, spot.place, Vector3.ONE * 0.001)
	kept.tell(0, WingOrder.of(LedWings.Order.FORM_UP))
	var again := _restart(back, 700)
	assert_eq((again.state.led_wings.values()[0] as LedWing).orders.size(), 1, "the old ones aren't left in the save")


func test_a_leader_who_doesnt_come_back_loses_it_and_its_pilots_go_home() -> void:
	var galaxy := _world()
	_summoned(galaxy)
	var back := _restart(galaxy, 600)
	var kept: LedWing = back.state.led_wings.values()[0]
	var order := back.led_wings.order_of(kept)
	back.led_wings.check(121.0)
	assert_true(back.state.led_wings.is_empty())
	assert_true(order.is_closed())
	var out: Array[Objective] = back.state.objectives.assigned_to(kept.members[0])
	assert_true(out.any(func(o: Objective) -> bool: return o.type == Objective.Type.DOCK), "the one out flying docks")
	assert_eq(back.state.objectives.assigned_to(kept.members[1]).size(), 0)


func test_an_order_whose_wing_is_gone_lets_its_pilots_go() -> void:
	var galaxy := _world()
	var w := _summoned(galaxy)
	galaxy.state.led_wings.clear()
	var back := _restart(galaxy, 600)
	for o in back.state.objectives.all():
		assert_ne(o.type, Objective.Type.LED_WING)
	for id in w.members:
		assert_eq(back.state.objectives.claimed_by(id).size(), 0)


func test_babylon_5_has_a_full_wing_for_a_commander_besides_its_patrols() -> void:
	var galaxy := _world()
	var base := _base(galaxy)
	var doctrine := base.faction.get_doctrine()
	var patrols := CommanderPatrol.wanted_fighters(doctrine, base, 0.0) + doctrine.hyperspace_patrol
	assert_gt(patrols, 0)
	galaxy.state.objectives.post(Objective.Type.PATROL, 0, base.faction_id, patrols, {"anchor_ship_id": base.ship_id}, "Patrol")
	var me := Build.player(galaxy, base, "Anna")
	galaxy.state.air_groups.add(base.ship_id, "Alpha Wing", me.pilot_id)
	galaxy.state.air_groups.tag(me)
	assert_true(galaxy.merit.set_rank(me, "Commander"))
	assert_eq(galaxy.led_wings.free_pilots(me, base).size(), 9, "%d on patrol" % patrols)
