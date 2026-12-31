extends GutTest
## Wings that players lead, slice 4 (#113; owner, 2026-12-30 and 2026-12-31): who may summon
## one, what it costs, its two orders, who joins, and when it goes home (LedWings). Flown:
## test_led_wings_flight.gd. Kept over a restart: test_led_wings_save.gd.

const Build := preload("res://tests/unit/build.gd")
const LADDER := ["Crewman", "Ensign", "Lieutenant", "Lieutenant Commander", "Commander", "Captain"]
const LIEUTENANT := 2

var galaxy: Galaxy
var wings: LedWings
var system: System
var ef: Faction
var raiders: Faction
var base: Ship
var _saved_tick: int


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = 100
	galaxy = Build.galaxy(self)
	galaxy.active_galaxy = true  # Requests are heard only in a world.
	wings = galaxy.led_wings
	system = Build.system(galaxy, "Here")
	ef = _faction("Earthforce", false)
	raiders = _faction("Raiders", true)
	galaxy.factions.set_score(ef, raiders, -30)
	galaxy.factions.set_score(raiders, ef, -30)
	base = Build.station(galaxy, system, "Base", ef)
	_stock(base, Build.STARFURY, 12)
	_give(galaxy.state.economy.treasury(ef), 10_000)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _faction(title: String, leader_pays: bool) -> Faction:
	var f := galaxy.factions.create(title, true)
	f.ranks = PackedStringArray(LADDER)
	f.doctrine = FactionDoctrine.new()
	f.doctrine.escort_fighters = 2
	f.doctrine.intercept_range = 20_000.0
	f.wing_rules = WingRules.new()
	f.wing_rules.pilots = {"Lieutenant": 3, "Lieutenant Commander": 5, "Commander": 9} as Dictionary[String, int]
	f.wing_rules.leader_pays = leader_pays
	f.wing_rules.kept_wings = PackedStringArray(["Cargo Flight"])
	return f


func _stock(station: Ship, id: StringName, count: int) -> void:
	for i in count:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = id
		(station.get_component(ShipStorage) as ShipStorage).stored().append(r)


func _give(account: Account, credits: int) -> void:
	galaxy.state.economy.ledger.mint(account, credits, "test")


func _pilots(count: int, rank := 1, wing := "Alpha", station := base) -> Array[Character]:
	var out: Array[Character] = []
	for i in count:
		var c := Build.npc(galaxy, station, "Pilot %d" % galaxy.ids.next_pilot(), rank)
		galaxy.state.air_groups.add(station.ship_id, wing, c.pilot_id)
		galaxy.state.air_groups.tag(c)
		out.append(c)
	return out


## This machine's player, a Lieutenant of [param side] in [param station]'s air group, flying
## [param from] m off it.
func _leader(from := 5000.0, side := ef, station := base) -> Character:
	var c := Build.player(galaxy, Build.starfury(galaxy, system, side, Vector3(0, 0, from)), "Anna", LIEUTENANT)
	galaxy.state.air_groups.add(station.ship_id, "Alpha", c.pilot_id)
	galaxy.state.air_groups.tag(c)
	return c


## Another player, on no connection here, in a fighter of [param side].
func _other(who: String, side: Faction, player_id := 77) -> Character:
	var ship := Build.starfury(galaxy, system, side, Vector3(3000, 0, 5000))
	var c := ship.spawn_crew(Character.pilot_data(who, side.faction_id, 1, galaxy.ids.next_pilot(), player_id, 0))
	if c.current_console == null:
		ShipLaunch.helm_console(ship).occupy(c)
	return c


func _wing() -> LedWing:
	return galaxy.state.led_wings.values()[0] if galaxy.state.led_wings else null


func _treasury() -> int:
	return galaxy.state.economy.treasury(ef).balance


func _reply(c: Character) -> String:
	return c.current_ship.comms.reply


func _dock_orders(pilots: Array) -> int:
	return pilots.filter(func(id: int) -> bool:
			return galaxy.state.objectives.assigned_to(id).any(
					func(o: Objective) -> bool: return o.type == Objective.Type.DOCK)).size()


## [param pilot], aboard the base, is out in a fighter now.
func _put_out(pilot: Character) -> Character:
	var data := pilot.serialize()
	pilot.free()
	var ship := Build.starfury(galaxy, system, ef, Vector3(1000.0 * data.pilot_id, 0, 9000))
	var c := ship.spawn_crew(data)
	if c.current_console == null:
		ShipLaunch.helm_console(ship).occupy(c)
	return c


## [param pilots] are out, and the server has looked: they have their first wages.
func _launched(pilots: Array[Character]) -> Array[Character]:
	var out: Array[Character] = []
	for pilot in pilots:
		out.append(_put_out(pilot))
	wings.check(0.5)
	return out


# Summons ----------------------------------------------------------------------------

func test_a_lieutenant_gets_three_pilots() -> void:
	_pilots(6)
	var me := _leader()
	wings.request_summon()  # The host's own call: the sender is this machine.
	assert_not_null(_wing())
	assert_eq(_wing().members.size(), 3)
	assert_eq(wings.order_of(_wing()).claims, _wing().members)
	assert_eq(_treasury(), 10_000, "nothing until they launch")
	assert_string_contains(_reply(me), "3 pilots from Base")


func test_higher_ranks_get_more() -> void:
	_pilots(12)
	var me := _leader()
	for want: Array in [[3, 5], [4, 9], [5, 9]]:  # A Captain as many as a Commander.
		me.rank = want[0]
		assert_eq(wings.free_pilots(me, base).size(), want[1], LADDER[want[0]])


func test_fewer_than_the_ranks_number_is_fine() -> void:
	_pilots(2)
	wings.summon(_leader())
	assert_eq(_wing().members.size(), 2)
	assert_eq(_treasury(), 10_000, "paid as they launch")


func test_too_low_a_rank_is_refused() -> void:
	_pilots(3)
	var me := _leader()
	me.rank = 1
	wings.request_summon()
	assert_null(_wing())
	assert_string_contains(_reply(me), "Lieutenant")
	assert_eq(_treasury(), 10_000)


func test_pilots_above_the_leader_dont_come() -> void:
	_pilots(2, LIEUTENANT + 1)
	_pilots(1, LIEUTENANT)
	wings.summon(_leader())
	assert_eq(_wing().members.size(), 1)


func test_the_patrol_and_the_shuttles_keep_their_pilots() -> void:
	var cargo := _pilots(2, 1, "Cargo Flight")  # First aboard: the patrol's places aren't theirs to fill.
	_pilots(5)
	galaxy.state.objectives.post(Objective.Type.PATROL, 0, ef.faction_id, 2, {"anchor_ship_id": base.ship_id}, "Patrol")
	galaxy.state.objectives.post(Objective.Type.REINFORCE, 0, ef.faction_id, 1, {"anchor_ship_id": base.ship_id}, "Help")
	wings.summon(_leader())
	assert_eq(_wing().members.size(), 2, "five, less two for the patrol and one promised elsewhere")
	for c in cargo:
		assert_does_not_have(_wing().members, c.pilot_id)


func test_a_pilot_with_an_order_isnt_free() -> void:
	var pilots := _pilots(3)
	galaxy.state.objectives.assign(Objective.Type.INTERCEPT, 0, pilots[0].pilot_id, ef.faction_id, {}, "Get them")
	wings.summon(_leader())
	assert_eq(_wing().members.size(), 2)
	assert_does_not_have(_wing().members, pilots[0].pilot_id)


func test_only_within_50_km_of_the_base() -> void:
	_pilots(3)
	var me := _leader(50_500.0)
	assert_string_contains(wings.summon(me), "50 km")
	me.current_ship.place(Transform3D(Basis(), Vector3(0, 0, 49_500)))
	assert_string_contains(wings.summon(me), "3 pilots")


func test_not_from_another_system() -> void:
	_pilots(3)
	var me := _leader()
	var there := Build.system(galaxy, "There")
	var ship := Build.starfury(galaxy, there, ef, Vector3(0, 0, 5000))
	var data := me.serialize()
	me.free()
	var c := ship.spawn_crew(data)
	assert_string_contains(wings.summon(c), "km from Base")


func test_aboard_only_from_the_ready_room() -> void:
	_pilots(3)
	var me := _leader()
	var data := me.serialize()
	me.free()
	me = base.spawn_crew(data)
	if me.current_console:
		me.current_console.vacate(me)
	assert_string_contains(wings.summon(me), "ready room")
	base.ready_room().occupy(me)
	assert_string_contains(wings.summon(me), "Launch within 2 minutes")
	var order := wings.order_of(_wing())
	assert_null(EscortDuty.charge_of(galaxy, order), "nobody to fly beside yet")
	assert_eq(EscortDuty.waits_at(galaxy, order), base, "they wait outside")


func test_a_treasury_that_cant_pay_sends_nobody() -> void:
	_pilots(3)
	var me := _leader()
	galaxy.state.economy.ledger.sink(galaxy.state.economy.treasury(ef), 9_701, "test")
	assert_string_contains(wings.summon(me), "Earthforce can't pay")
	assert_null(_wing())
	assert_eq(_treasury(), 299, "nothing taken")


func test_a_raider_pays_from_their_own_wallet() -> void:
	var carrier := Build.station(galaxy, system, "Den", raiders, Vector3(200_000, 0, 0))
	_stock(carrier, Build.STARFURY, 4)
	var pilots := _pilots(3, 1, "Raider Wing", carrier)
	var me := _leader(5000.0, raiders, carrier)
	me.current_ship.place(Transform3D(Basis(), Vector3(200_000, 0, 9000)))
	assert_string_contains(wings.summon(me), "you don't have")
	_give(galaxy.state.economy.wallet_of(me), 1000)
	wings.summon(me)
	assert_not_null(_wing())
	_launched(pilots)
	assert_eq(galaxy.state.economy.wallet_of(me).balance, 700)
	assert_eq(_treasury(), 10_000)


func test_one_wing_at_a_time() -> void:
	_pilots(6)
	var me := _leader()
	wings.summon(me)
	assert_string_contains(wings.summon(me), "already")
	assert_eq(galaxy.state.led_wings.size(), 1)
	assert_eq(_treasury(), 10_000, "nobody has launched")


func test_no_base_no_wing_and_no_rules_no_wing() -> void:
	_pilots(3)
	var me := _leader()
	me.wing_carrier_id = 0
	assert_string_contains(wings.summon(me), "no home base")
	ef.wing_rules = null
	assert_string_contains(wings.summon(me), "your side lends none")


func test_an_escort_and_a_wing_would_fly_in_the_same_places() -> void:
	_pilots(5)
	var me := _leader()
	EscortDuty.post(galaxy, 0, base, me.current_ship, EscortDuty.pilots_for(galaxy, base, 1, false))
	assert_string_contains(wings.summon(me), "escort")
	EscortDuty.finish(galaxy, EscortDuty.order_for(galaxy, me.current_ship.ship_id))


func test_the_ready_room_keeps_their_fighters() -> void:
	_pilots(1)
	wings.summon(_leader())
	var visitor := Build.npc(galaxy, base, "Somebody")
	var reserve := LaunchReserve.new(base, visitor)
	var held := (base.get_component(ShipStorage) as ShipStorage).stored().filter(reserve.holds)
	assert_eq(held.size(), 1)


# Wages ------------------------------------------------------------------------------

func test_the_first_wages_are_paid_as_each_pilot_launches() -> void:
	var pilots := _pilots(3)
	wings.summon(_leader())
	wings.check(400.0)
	assert_eq(_treasury(), 10_000, "all aboard: nothing is due, however long")
	var first := _put_out(pilots[0])
	wings.check(0.5)
	assert_eq(_treasury(), 9_900)
	wings.check(0.5)
	assert_eq(_treasury(), 9_900, "once")
	_put_out(pilots[1])
	_put_out(pilots[2])
	wings.check(0.5)
	assert_eq(_treasury(), 9_700)
	assert_true(first.pilot_id in _wing().members)


func test_summoned_and_sent_home_over_and_over_costs_nothing() -> void:
	_pilots(3)
	var me := _leader()
	for i in 10:
		assert_string_contains(wings.summon(me), "3 pilots")
		wings.check(0.5)
		wings.give_order(me, LedWings.Order.RETURN_TO_BASE)
	assert_null(_wing())
	assert_eq(_treasury(), 10_000)


func test_wages_every_five_minutes_for_those_still_in_it() -> void:
	var pilots := _pilots(3)
	wings.summon(_leader())
	_launched(pilots)
	wings.check(299.0)
	assert_eq(_treasury(), 9_700)
	EscortDuty.lost(galaxy, _wing().members[0])
	wings.check(2.0)
	assert_eq(_wing().members.size(), 2)
	assert_eq(_treasury(), 9_500)
	wings.check(299.0)
	assert_eq(_treasury(), 9_300, "300 s after the last, not after the look")


func test_a_pilot_nobody_can_pay_at_launch_ends_it() -> void:
	var pilots := _pilots(3)
	var me := _leader()
	wings.summon(me)
	galaxy.state.economy.ledger.sink(galaxy.state.economy.treasury(ef), 9_950, "spent since")
	_launched([pilots[0]] as Array[Character])
	assert_null(_wing())
	assert_eq(_treasury(), 50)
	assert_string_contains(_reply(me), "nobody pays")


func test_unpaid_it_goes_home() -> void:
	var pilots := _pilots(3)
	var me := _leader()
	wings.summon(me)
	_launched(pilots)
	var order := wings.order_of(_wing())
	galaxy.state.economy.ledger.sink(galaxy.state.economy.treasury(ef), 9_401, "test")
	wings.check(300.0)
	assert_null(_wing())
	assert_true(order.is_closed())
	assert_eq(_treasury(), 299, "whole or not at all")
	assert_string_contains(_reply(me), "nobody pays")


# Orders -----------------------------------------------------------------------------

func test_they_fly_beside_the_leader() -> void:
	_pilots(2)
	var me := _leader()
	wings.summon(me)
	var order := wings.order_of(_wing())
	assert_eq(EscortDuty.charge_of(galaxy, order), me.current_ship)
	assert_eq(EscortDuty.place_of(order, _wing().members[1]), 1)
	assert_false(EscortDuty.is_over(galaxy, order))
	wings.request_order(LedWings.Order.FORM_UP, 0)
	assert_string_contains(_reply(me), "forms up")
	assert_not_null(_wing())


func test_they_hold_formation_and_dont_fight() -> void:
	var pilot := _put_out(_pilots(1)[0])
	var enemy := Build.starfury(galaxy, system, raiders, pilot.current_ship.global_position + Vector3(0, 0, -2000))
	Build.npc(galaxy, enemy, "Raider")
	pilot.current_ship.detected_ships.append(enemy)
	assert_false(LedWings.holds_fire(pilot, galaxy))
	assert_eq(Engagement.pick_target(pilot, enemy), enemy, "with no wing it would")
	var order := galaxy.state.objectives.post(Objective.Type.LED_WING, 0, ef.faction_id, 1,
			{"anchor_ship_id": base.ship_id}, "Fly")
	EscortDuty.give_to(galaxy, order, [pilot] as Array[Character])
	assert_true(LedWings.holds_fire(pilot, galaxy))
	assert_null(Engagement.pick_target(pilot, enemy))


func test_the_wing_is_sent_home() -> void:
	var pilots := _pilots(3)
	var me := _leader()
	wings.summon(me)
	var out := _launched([pilots[0]] as Array[Character])[0]
	var ids := _wing().members.duplicate()
	var order := wings.order_of(_wing())
	wings.request_order(LedWings.Order.RETURN_TO_BASE, 0)
	assert_null(_wing())
	assert_true(order.is_closed())
	assert_eq(_dock_orders([out.pilot_id]), 1)
	assert_eq(_dock_orders(ids), 1, "those still aboard have nowhere to go")
	assert_string_contains(_reply(me), "returns to base")
	wings.check(300.0)
	assert_eq(_treasury(), 9_900, "no more wages")
	assert_string_contains(wings.summon(me), "2 pilots", "those aboard are free again")


func test_one_wingman_is_sent_home() -> void:
	_pilots(3)
	wings.summon(_leader())
	var id := _wing().members[1]
	wings.request_order(LedWings.Order.RETURN_TO_BASE, id)
	assert_eq(_wing().members.size(), 2)
	assert_does_not_have(wings.order_of(_wing()).claims, id)
	assert_eq(EscortDuty.place_of(wings.order_of(_wing()), _wing().members[1]), 2, "the others keep their places")


func test_orders_a_client_makes_up_are_refused() -> void:
	var pilots := _pilots(4)
	var me := _leader()
	wings.request_order(LedWings.Order.RETURN_TO_BASE, 0)
	assert_string_contains(_reply(me), "lead no wing")
	wings.summon(me)
	var outside := pilots.filter(func(c: Character) -> bool: return not c.pilot_id in _wing().members)[0] as Character
	wings.request_order(LedWings.Order.RETURN_TO_BASE, outside.pilot_id)
	assert_string_contains(_reply(me), "Not in your wing")
	wings.request_order(99, 0)
	assert_string_contains(_reply(me), "No such order")
	assert_eq(_wing().members.size(), 3)


func test_a_member_cant_order_the_wing() -> void:
	_pilots(2)
	wings.summon(_leader())
	var friend := _other("Ben", ef)
	wings.join(friend, "Anna")
	assert_string_contains(wings.give_order(friend, LedWings.Order.RETURN_TO_BASE), "lead no wing")
	assert_not_null(_wing())


# Members ----------------------------------------------------------------------------

func test_a_player_joins_on_top_costs_nothing_and_leaves() -> void:
	var pilots := _pilots(3)
	var me := _leader()
	wings.summon(me)
	_launched(pilots)
	var friend := _other("Ben", ef)  # The lowest rank.
	assert_string_contains(wings.join(friend, "anna"), "Anna's wing")
	assert_string_contains(_reply(me), "Ben joins")
	wings.check(300.0)
	assert_eq(_wing().members.size(), 4)
	assert_eq(_treasury(), 9_400, "three pilots' wages")
	assert_string_contains(wings.join(friend, "Anna"), "first")
	wings.leave(friend)
	assert_eq(_wing().members.size(), 3)


func test_a_player_told_to_go_home_may_stay() -> void:
	_pilots(2)
	wings.summon(_leader())
	var friend := _other("Ben", ef)
	wings.join(friend, "Anna")
	wings.give_order(_leader_now(), LedWings.Order.RETURN_TO_BASE, friend.pilot_id)
	assert_has(_wing().members, friend.pilot_id)


func _leader_now() -> Character:
	return galaxy.zones.character_by_pilot_id(_wing().leader_pilot_id)


func test_nobody_learns_who_is_under_cover() -> void:
	var den := Build.station(galaxy, system, "Den", raiders, Vector3(0, 0, 9000))
	_stock(den, Build.STARFURY, 4)
	_pilots(2, 1, "Raider Wing", den)
	var me := _leader(5000.0, raiders, den)
	me.cover_faction_id = ef.faction_id
	_give(galaxy.state.economy.wallet_of(me), 1000)
	wings.summon(me)
	assert_not_null(_wing())
	var victim := _other("Ben", ef)
	assert_eq(wings.join(victim, "Anna"), wings.join(victim, "Nobody At All"), "the same answer")
	assert_does_not_have(_wing().members, victim.pilot_id)
	var order := wings.order_of(_wing())
	assert_does_not_have(galaxy.replicator.relevant_for(victim), order)
	assert_does_not_have(galaxy.replicator.relevant_for(me), order)
	# And with a place open, for the moment it takes to close it.
	galaxy.state.objectives.set_slots(order.id, 9)
	var ally := _other("Cleo", raiders, 78)
	assert_does_not_have(galaxy.replicator.relevant_for(ally), order)


func test_an_undercover_player_is_refused_like_any_other_side() -> void:
	_pilots(2)
	wings.summon(_leader())
	var spy := _other("Spy", raiders)
	spy.cover_faction_id = ef.faction_id
	assert_eq(wings.join(spy, "Anna"), "No such wing for you to join")


# Its end ----------------------------------------------------------------------------

func test_a_docked_leader_has_two_minutes() -> void:
	_pilots(3)
	var me := _leader()
	wings.summon(me)
	var data := me.serialize()
	var ship := me.current_ship
	me.free()
	base.spawn_crew(data)
	ship.free()
	wings.check(119.0)
	assert_not_null(_wing())
	assert_eq(EscortDuty.waits_at(galaxy, wings.order_of(_wing())), base)
	wings.check(2.0)
	assert_null(_wing())


func test_back_in_time_the_two_minutes_start_again() -> void:
	_pilots(3)
	var me := _leader()
	wings.summon(me)
	me.pilot_disconnected()
	wings.check(119.0)
	me.player_connected = true
	wings.check(1.0)
	me.player_connected = false
	wings.check(119.0)
	assert_not_null(_wing())
	wings.check(1.0)
	assert_null(_wing())


func test_shot_down_the_wing_goes_home_and_they_hear_it_when_back() -> void:
	_pilots(3)
	var me := _leader()
	wings.summon(me)
	var order := wings.order_of(_wing())
	me.current_ship.health = 0
	assert_null(_wing())
	assert_true(order.is_closed())
	await wait_physics_frames(3)
	wings.check(0.5)
	var back := galaxy.zones.player_character(me.get_player_id() if is_instance_valid(me) else 1)
	assert_not_null(back)
	assert_string_contains(_reply(back), "shot down")


func test_lost_to_something_else_they_hear_what_and_not_that_they_were_shot_down() -> void:
	_pilots(3)
	var me := _leader()
	wings.summon(me)
	me.current_ship.destroy("it touched the jump vortex")
	assert_null(_wing())
	await wait_physics_frames(3)
	wings.check(0.5)
	var back := galaxy.zones.player_character(me.get_player_id() if is_instance_valid(me) else 1)
	assert_not_null(back)
	var said := _reply(back)
	assert_string_contains(said, "touched the jump vortex")
	assert_eq(said.find("shot down"), -1, said)


func test_a_demoted_leader_keeps_it() -> void:
	_pilots(3)
	var me := _leader()
	wings.summon(me)
	me.rank = 0
	wings.check(300.0)
	assert_eq(_wing().members.size(), 3)
	assert_string_contains(wings.give_order(me, LedWings.Order.FORM_UP), "forms up")


func test_with_every_pilot_lost_it_is_over() -> void:
	_pilots(2)
	var me := _leader()
	wings.summon(me)
	for id: int in _wing().members.duplicate():
		EscortDuty.lost(galaxy, id)
	wings.check(0.5)
	assert_null(_wing())
	assert_string_contains(_reply(me), "no pilots are left")


func test_the_base_gone_they_dock_at_another() -> void:
	var pilots := _pilots(1)
	var other := Build.station(galaxy, system, "Other", ef, Vector3(90_000, 0, 0))
	wings.summon(_leader())
	var out := _put_out(pilots[0])
	base.free()
	wings.check(0.5)
	assert_null(_wing())
	var orders := galaxy.state.objectives.assigned_to(out.pilot_id)
	assert_eq(orders.size(), 1)
	assert_eq(orders[0].params.carrier_id, other.ship_id)


# Rules and rank -----------------------------------------------------------------------

func test_the_scenarios_numbers() -> void:
	var sandbox := ScenarioLoader.build_factions(load(Content.path_of(&"b5:sandbox")))
	for title in ["Earthforce", "Babylon 5"]:
		var f := sandbox.find_by_name(title)
		var got: Array = ["Ensign", "Lieutenant", "Lieutenant Commander", "Commander"].map(
				func(r: String) -> int: return f.wing_rules.pilots_for(f.get_ranks().find(r), f.get_ranks()))
		assert_eq(got, [0, 3, 5, 9], title)
		assert_false(f.wing_rules.leader_pays)
		assert_eq(f.wing_rules.wage, 100)
	assert_true(sandbox.find_by_name("Raiders").wing_rules.leader_pays)
	assert_null(sandbox.find_by_name("Jovian Colonies").wing_rules)
	assert_not_null(ScenarioLoader.build_factions(load(Content.path_of(&"b5:testbox"))).find_by_name("Babylon 5").wing_rules)


func test_bad_rules_are_refused() -> void:
	var rules := WingRules.new()
	assert_eq(rules.problems(PackedStringArray(LADDER), PackedStringArray()).size(), 1, "nobody gets any")
	rules.pilots = {"Admiral": 3, "Ensign": 0} as Dictionary[String, int]
	rules.wage = -1
	rules.kept_wings = PackedStringArray(["Typo"])
	assert_eq(rules.problems(PackedStringArray(LADDER), PackedStringArray(["Alpha"])).size(), 4)


func test_the_hosts_rank_command_lasts() -> void:
	ef.merit_rules = MeritRules.new()
	ef.merit_rules.ranks = {"Ensign": 100, "Lieutenant": 300} as Dictionary[String, int]
	var me := _leader()
	me.rank = 0
	assert_false(galaxy.merit.set_rank(me, "Admiral"))
	assert_true(galaxy.merit.set_rank(me, "Lieutenant Commander"))
	assert_eq(me.rank, 3)
	assert_eq(galaxy.merit.status_of(me).total, 300)
	galaxy.merit.set_rank(me, "Ensign")
	assert_eq(galaxy.merit.status_of(me).total, 100, "or they'd be promoted again at once")
	assert_eq(galaxy.state.promoted_rank(me.get_player_id(), "Earthforce"), "Ensign")
