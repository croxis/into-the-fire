extends GutTest
## The combat orders of a led wing, slice 6 (#115; owner, 2026-12-31): what a leader may order, whom each
## order lets a pilot fight, and what becomes of one whose target is gone. Flown: test_wing_orders_flight.gd.
## By the menu: test_wing_menu.gd. The wing itself: test_led_wings.gd.

const Build := preload("res://tests/unit/build.gd")
const LADDER := ["Crewman", "Ensign", "Lieutenant"]

var galaxy: Galaxy
var wings: LedWings
var system: System
var ef: Faction
var raiders: Faction
var base: Ship
var me: Character
var w: LedWing
## The wing's NPCs, out flying: 200, 400 and 600 m beside the leader, who is at the origin.
var pilots: Array[Character] = []
var _saved_tick: int


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = 100
	galaxy = Build.galaxy(self)
	galaxy.active_galaxy = true
	wings = galaxy.led_wings
	system = Build.system(galaxy, "Here")
	ef = _faction("Earthforce")
	raiders = _faction("Raiders")
	galaxy.factions.set_score(ef, raiders, -30)
	base = Build.station(galaxy, system, "Base", ef, Vector3(0, 0, 30_000))
	galaxy.state.economy.ledger.mint(galaxy.state.economy.treasury(ef), 10_000, "test")
	me = _in_group(Build.player(galaxy, Build.starfury(galaxy, system, ef), "Anna", 2))
	var aboard: Array[Character] = []
	for i in 3:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = Build.STARFURY
		(base.get_component(ShipStorage) as ShipStorage).stored().append(r)
		aboard.append(_in_group(Build.npc(galaxy, base, "Pilot %d" % (i + 1), 1)))
	wings.summon(me)
	w = galaxy.state.led_wings.values()[0]
	pilots.clear()
	for i in 3:
		var data := aboard[i].serialize()
		aboard[i].free()
		pilots.append(_fly(data, system, Vector3(200.0 * (i + 1), 0, 0)))
	wings.check(0.5)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _faction(title: String) -> Faction:
	var f := galaxy.factions.create(title, true)
	f.ranks = PackedStringArray(LADDER)
	f.doctrine = FactionDoctrine.new()
	f.doctrine.intercept_range = 5000.0
	f.doctrine.retreat_when_hull_percent = 0.25
	f.wing_rules = WingRules.new()
	f.wing_rules.pilots = {"Lieutenant": 3} as Dictionary[String, int]
	return f


func _in_group(c: Character) -> Character:
	galaxy.state.air_groups.add(base.ship_id, "Alpha", c.pilot_id)
	galaxy.state.air_groups.tag(c)
	return c


func _fly(data: Dictionary, where: System, at: Vector3) -> Character:
	var ship := Build.starfury(galaxy, where, ef, at)
	var c := ship.spawn_crew(data)
	if c.current_console == null:
		ShipLaunch.helm_console(ship).occupy(c)
	return c


## A player of [param side] on no connection here, in a fighter at [param at].
func _other(who: String, side: Faction, at: Vector3, player_id := 77) -> Character:
	return Build.starfury(galaxy, system, side, at).spawn_crew(
			Character.pilot_data(who, side.faction_id, 1, galaxy.ids.next_pilot(), player_id, 0))


## A Raider fighter at [param at], which the leader's ship sees unless [param hidden].
func _enemy(at: Vector3, hidden := false, where := system) -> Ship:
	var ship := Build.starfury(galaxy, where, raiders, at)
	ship.name = "Raider %d" % ship.ship_id
	Build.npc(galaxy, ship, "Raider")
	if not hidden:
		me.current_ship.detected_ships.append(ship)
	return ship


## A Raider's cargo shuttle that passes for Earthforce's, in the leader's sight.
func _under_cover() -> Ship:
	var spy := Build.ship(galaxy, system, &"b5:ea_shuttle_cargo", raiders, Vector3(0, 0, 2000))
	spy.transponder.cover_faction_id = ef.faction_id
	me.current_ship.detected_ships.append(spy)
	return spy


func _reply(c := me) -> String:
	return c.current_ship.comms.reply


func _order(order: LedWings.Order, pilot_id := 0, target: Ship = null) -> String:
	wings.request_order(order, pilot_id, target.ship_id if target else 0)
	return _reply()


# Whom each lets them fight ------------------------------------------------------------

func test_formed_up_they_never_fire_even_when_shot_at() -> void:
	var enemy := _enemy(Vector3(0, 0, -500))
	assert_null(Engagement.pick_target(pilots[0]), "nothing ordered yet")
	pilots[0].current_ship.health -= 10
	assert_null(Engagement.pick_target(pilots[0], enemy))
	_order(LedWings.Order.ENGAGE_AT_WILL)
	assert_eq(Engagement.pick_target(pilots[0]), enemy)
	assert_string_contains(_order(LedWings.Order.FORM_UP), "forms up")
	assert_null(Engagement.pick_target(pilots[0], enemy), "that breaks off a fight")


func test_attack_goes_for_the_target_past_nearer_ones_and_beyond_their_own_range() -> void:
	var near := _enemy(Vector3(0, 0, -1000))
	var far := _enemy(Vector3(0, 0, -20_000))
	assert_string_contains(_order(LedWings.Order.ATTACK, 0, far), "attacks " + far.name)
	for pilot in pilots:
		assert_eq(Engagement.pick_target(pilot), far)
		assert_eq(Engagement.pick_target(pilot, near), far, "it leaves the fight it is in")


## Shot at, a leader has the wing attack a neutral (#121), which never touched the wingmen: they go for it,
## for as long as the leader could.
func test_attack_goes_for_a_neutral_that_shot_the_leader() -> void:
	var neutral := _other("Cal", _faction("Narn"), Vector3(0, 0, -9000)).current_ship
	me.current_ship.detected_ships.append(neutral)
	assert_string_contains(_order(LedWings.Order.ATTACK, 0, neutral), "is not hostile")
	var shot := Shot.new(Vector3.ZERO, Vector3.FORWARD, 0, 1.0, neutral)
	shot.side = neutral.faction
	me.current_ship.take_shot(1.0, shot)
	assert_string_contains(_order(LedWings.Order.ATTACK, 0, neutral), "attacks " + neutral.name)
	wings.check(LedWings.LOST_SECONDS + 1.0)
	for pilot in pilots:
		assert_eq(Engagement.pick_target(pilot), neutral)
	NetworkTime._tick += DamageLog.FIGHTS_BACK_TICKS + 1
	assert_null(Engagement.pick_target(pilots[0]), "forgotten")
	wings.check(LedWings.LOST_SECONDS + 1.0)
	assert_eq(w.order_of(pilots[0].pilot_id), LedWings.Order.COVER)


func test_engage_at_will_has_their_own_range_and_no_leash() -> void:
	var enemy := _enemy(Vector3(8000, 0, 0))
	assert_string_contains(_order(LedWings.Order.ENGAGE_AT_WILL), "engages at will")
	assert_null(Engagement.pick_target(pilots[0]), "beyond 5 km from it")
	pilots[0].current_ship.place(Transform3D(Basis(), Vector3(6000, 0, 0)))
	assert_eq(Engagement.pick_target(pilots[0]), enemy, "however far from the leader")


func test_covering_the_leader_fights_only_near_them() -> void:
	var enemy := _enemy(Vector3(8000, 0, 0))
	assert_string_contains(_order(LedWings.Order.COVER), "covers you")
	pilots[0].current_ship.place(Transform3D(Basis(), Vector3(6000, 0, 0)))
	assert_null(Engagement.pick_target(pilots[0], enemy), "8 km from the leader")
	enemy.place(Transform3D(Basis(), Vector3(4500, 0, 0)))
	assert_eq(Engagement.pick_target(pilots[0]), enemy)


func test_covering_a_ship_fights_only_near_that() -> void:
	var friend := _other("Ben", ef, Vector3(0, 0, 9000)).current_ship
	var by_me := _enemy(Vector3(0, 0, -1000))
	assert_string_contains(_order(LedWings.Order.COVER, 0, friend), "covers " + friend.name)
	pilots[0].current_ship.place(Transform3D(Basis(), Vector3(0, 0, 3500)))
	assert_null(Engagement.pick_target(pilots[0]), "near the leader, and not near the friend")
	by_me.place(Transform3D(Basis(), Vector3(0, 0, 6000)))
	assert_eq(Engagement.pick_target(pilots[0]), by_me)


## A neutral that hits the ship a wing covers is fair game to the wing (#121).
func test_covering_a_ship_fights_back_for_it() -> void:
	var friend := _other("Ben", ef, Vector3(0, 0, 3000)).current_ship
	var neutral := _other("Cal", _faction("Narn"), Vector3(0, 0, 4000)).current_ship
	pilots[0].current_ship.detected_ships.append(neutral)
	assert_string_contains(_order(LedWings.Order.COVER, 0, friend), "covers " + friend.name)
	assert_null(Engagement.pick_target(pilots[0]), "neutral")
	var shot := Shot.new(Vector3.ZERO, Vector3.FORWARD, 0, 1.0, neutral)
	shot.side = neutral.faction
	friend.take_shot(1.0, shot)
	assert_eq(Engagement.pick_target(pilots[0]), neutral, "it hit the one they cover")


func test_holding_fights_only_near_the_spot_wherever_the_leader_is() -> void:
	assert_string_contains(_order(LedWings.Order.HOLD_HERE), "holds here")
	me.current_ship.place(Transform3D(Basis(), Vector3(0, 0, -20_000)))
	var enemy := _enemy(Vector3(3000, 0, 0))
	assert_eq(Engagement.pick_target(pilots[0]), enemy)
	enemy.place(Transform3D(Basis(), Vector3(7000, 0, 0)))
	pilots[0].current_ship.place(Transform3D(Basis(), Vector3(4000, 0, 0)))
	assert_null(Engagement.pick_target(pilots[0], enemy), "it isn't drawn away")


func test_badly_damaged_they_fight_nobody_whatever_the_order() -> void:
	var enemy := _enemy(Vector3(0, 0, -1000))
	pilots[0].current_ship.health = int(pilots[0].current_ship.max_health * 0.2)
	for order: LedWings.Order in [LedWings.Order.ATTACK, LedWings.Order.ENGAGE_AT_WILL, LedWings.Order.COVER,
			LedWings.Order.HOLD_HERE]:
		_order(order, 0, enemy if order == LedWings.Order.ATTACK else null)
		assert_null(Engagement.pick_target(pilots[0]), LedWings.Order.find_key(order))
		assert_not_null(Engagement.pick_target(pilots[1]), LedWings.Order.find_key(order))


func test_no_order_lets_them_fight_what_nobody_sees() -> void:
	var enemy := _enemy(Vector3(0, 0, -1000))
	for order: LedWings.Order in [LedWings.Order.ATTACK, LedWings.Order.ENGAGE_AT_WILL, LedWings.Order.COVER,
			LedWings.Order.HOLD_HERE]:
		_order(order, 0, enemy if order == LedWings.Order.ATTACK else null)
		me.current_ship.detected_ships.clear()
		assert_null(Engagement.pick_target(pilots[0], enemy), LedWings.Order.find_key(order))
		me.current_ship.detected_ships.append(enemy)


func test_one_wingman_has_their_own_order_until_the_next_for_all() -> void:
	var enemy := _enemy(Vector3(0, 0, -1000))
	assert_string_contains(_order(LedWings.Order.ATTACK, pilots[1].pilot_id, enemy), "Pilot 2 attacks")
	assert_eq(Engagement.pick_target(pilots[1]), enemy)
	assert_null(Engagement.pick_target(pilots[0]))
	_order(LedWings.Order.HOLD_HERE)
	assert_eq(w.order_of(pilots[1].pilot_id), LedWings.Order.HOLD_HERE)
	_order(LedWings.Order.FORM_UP, pilots[1].pilot_id)
	assert_eq(w.order_of(pilots[1].pilot_id), LedWings.Order.FORM_UP)
	assert_eq(w.order_of(pilots[0].pilot_id), LedWings.Order.HOLD_HERE)


# What a client may ask ----------------------------------------------------------------

func test_a_target_made_up_or_unseen_or_elsewhere_reads_the_same() -> void:
	var there := Build.system(galaxy, "There")
	var hidden := _enemy(Vector3(0, 0, -1000), true)
	var elsewhere := _enemy(Vector3(0, 0, -1000), true, there)
	var own_elsewhere := Build.starfury(galaxy, there, ef)  # In their side's picture all the same.
	for order: LedWings.Order in [LedWings.Order.ATTACK, LedWings.Order.COVER]:
		for id: int in [999_999, -1, hidden.ship_id, elsewhere.ship_id, own_elsewhere.ship_id]:
			wings.request_order(order, 0, id)
			assert_eq(_reply(), "No contact with that target", "%s %d" % [LedWings.Order.find_key(order), id])
	wings.request_order(LedWings.Order.ATTACK, 0)
	assert_eq(_reply(), "No contact with that target", "none named")
	assert_eq(w.orders.size(), 0)


func test_a_friend_isnt_attacked_and_a_raider_under_cover_reads_like_one() -> void:
	var friend := _other("Ben", ef, Vector3(0, 0, 1000)).current_ship
	var spy := _under_cover()
	assert_false(Hostility.hostile_to(me, spy, false), "taken for a friend")
	assert_eq(_order(LedWings.Order.ATTACK, 0, friend), "%s is not hostile" % friend.name)
	assert_eq(_order(LedWings.Order.ATTACK, 0, spy), "%s is not hostile" % spy.name)
	assert_string_contains(_order(LedWings.Order.COVER, 0, spy), "covers")


func test_an_enemy_isnt_covered() -> void:
	var enemy := _enemy(Vector3(0, 0, -1000))
	assert_eq(_order(LedWings.Order.COVER, 0, enemy), "%s is hostile" % enemy.name)
	assert_eq(w.orders.size(), 0)


func test_two_wingmen_cant_cover_each_other() -> void:
	var a := pilots[0]
	var b := pilots[1]
	assert_string_contains(_order(LedWings.Order.COVER, a.pilot_id, a.current_ship), "their own ship")
	assert_string_contains(_order(LedWings.Order.COVER, a.pilot_id, b.current_ship), "covers")
	assert_string_contains(_order(LedWings.Order.COVER, b.pilot_id, a.current_ship), "covers somebody already")
	_order(LedWings.Order.COVER, 0, b.current_ship)
	assert_eq(WingDuty.covered_by(a, galaxy, w.given_to(a.pilot_id)), b.current_ship)
	assert_null(WingDuty.covered_by(b, galaxy, w.given_to(b.pilot_id)), "not itself: the leader")
	assert_eq(_order(LedWings.Order.COVER, 0, me.current_ship), "Your wing covers you")


func test_holding_takes_a_leader_out_flying_and_not_in_hyperspace() -> void:
	var hyperspace: System = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	var data := me.serialize()
	me.current_ship.free()
	me = _fly(data, hyperspace, Vector3.ZERO)
	assert_string_contains(_order(LedWings.Order.HOLD_HERE), "hyperspace")
	data = me.serialize()
	me.current_ship.free()
	me = base.spawn_crew(data)
	assert_string_contains(_order(LedWings.Order.HOLD_HERE), "out flying")
	assert_eq(w.orders.size(), 0)


func test_only_the_leader_orders() -> void:
	var enemy := _enemy(Vector3(0, 0, -1000))
	var friend := _other("Ben", ef, Vector3(500, 0, 500))
	wings.join(friend, "Anna")
	assert_eq(wings.give_order(friend, LedWings.Order.ATTACK, 0, enemy.ship_id), "You lead no wing")


# Players in it ------------------------------------------------------------------------

func test_players_read_the_order_and_whoever_joins_later_has_it_too() -> void:
	var enemy := _enemy(Vector3(0, 0, -1000))
	var ben := _other("Ben", ef, Vector3(500, 0, 500))
	wings.join(ben, "Anna")
	_order(LedWings.Order.ATTACK, 0, enemy)
	assert_string_contains(_reply(ben), "attack " + enemy.name)
	assert_eq(w.order_of(ben.pilot_id), LedWings.Order.ATTACK)
	assert_null(CrewOrders.held_claim(ben, galaxy), "they do as they like")
	var cleo := _other("Cleo", ef, Vector3(500, 0, 900), 78)
	wings.join(cleo, "Anna")
	assert_eq(w.order_of(cleo.pilot_id), LedWings.Order.ATTACK)


# A target that is gone ----------------------------------------------------------------

func test_a_target_destroyed_makes_them_cover_the_leader_who_is_told() -> void:
	var enemy := _enemy(Vector3(0, 0, -1000))
	var other := _enemy(Vector3(1000, 0, 0))
	var its_name := String(enemy.name)
	var ben := _other("Ben", ef, Vector3(500, 0, 500))
	wings.join(ben, "Anna")
	_order(LedWings.Order.ATTACK, 0, enemy)
	enemy.free()
	wings.check(0.5)
	assert_eq(w.order_of(pilots[0].pilot_id), LedWings.Order.ATTACK, "sensors may only have lost it for a moment")
	assert_eq(Engagement.pick_target(pilots[0]), other, "and meanwhile they cover the leader")
	wings.check(5.0)
	assert_eq(w.order_of(pilots[0].pilot_id), LedWings.Order.COVER)
	assert_eq(_reply(), its_name + " is gone: your wing covers you")
	assert_string_contains(_reply(ben), "cover me")


func test_a_target_out_of_sight_for_a_moment_is_still_the_target() -> void:
	var enemy := _enemy(Vector3(0, 0, -1000))
	_order(LedWings.Order.ATTACK, 0, enemy)
	for i in 3:
		me.current_ship.detected_ships.clear()
		wings.check(4.0)
		me.current_ship.detected_ships.append(enemy)
		wings.check(0.5)
	assert_eq(Engagement.pick_target(pilots[0]), enemy)
	me.current_ship.detected_ships.clear()
	wings.check(4.0)
	wings.check(1.0)
	assert_eq(w.order_of(pilots[0].pilot_id), LedWings.Order.COVER)


func test_a_target_that_jumped_is_gone_and_so_is_one_nobody_is_left_beside() -> void:
	var there := Build.system(galaxy, "There")
	var enemy := _enemy(Vector3(0, 0, -1000))
	_order(LedWings.Order.ATTACK, 0, enemy)
	var id := enemy.ship_id
	enemy.free()
	var again := _enemy(Vector3.ZERO, false, there)  # As a jump does: a new node with the same ID.
	again.ship_id = id
	wings.check(5.0)
	assert_eq(w.order_of(pilots[0].pilot_id), LedWings.Order.COVER)


func test_two_with_targets_of_their_own_are_told_of_together() -> void:
	var one := _enemy(Vector3(0, 0, -1000))
	var its_name := String(one.name)
	_order(LedWings.Order.ATTACK, pilots[0].pilot_id, one)
	_order(LedWings.Order.ATTACK, pilots[1].pilot_id, one)
	one.free()
	wings.check(5.0)
	assert_string_contains(_reply(), "%s is gone" % its_name)
	assert_string_contains(_reply(), "Pilot 1")
	assert_string_contains(_reply(), "Pilot 2 cover you")


func test_a_ship_covered_that_is_gone_or_turns_out_hostile_is_covered_no_more() -> void:
	var spy := _under_cover()
	_order(LedWings.Order.COVER, 0, spy)
	assert_eq(WingDuty.covered_by(pilots[0], galaxy, w.given_to(pilots[0].pilot_id)), spy)
	spy.transponder.blown = true
	wings.check(0.5)
	assert_null(WingDuty.covered_by(pilots[0], galaxy, w.given_to(pilots[0].pilot_id)), "at once")
	wings.check(5.0)
	assert_eq(w.given_to(pilots[0].pilot_id).target_id, 0)
	assert_eq(w.order_of(pilots[0].pilot_id), LedWings.Order.COVER, "the leader now")


# The leader comes and goes ------------------------------------------------------------

func test_those_holding_stay_when_the_leader_leaves_the_system() -> void:
	_order(LedWings.Order.HOLD_HERE)
	var there := Build.system(galaxy, "There")
	var data := me.serialize()
	me.current_ship.free()
	me = _fly(data, there, Vector3.ZERO)
	wings.check(0.5)
	assert_true(WingDuty.has_post(pilots[0], galaxy))
	assert_eq(w.given_to(pilots[0].pilot_id).system, "Here")
	assert_string_contains(_order(LedWings.Order.FORM_UP), "forms up", "an order reaches them there")
	assert_false(WingDuty.has_post(pilots[0], galaxy))
	assert_eq(EscortDuty.system_to_reach(galaxy, wings.order_of(w), pilots[0].current_ship), there, "and they come")


func test_orders_outlast_the_leaders_ship() -> void:
	# Each launch and jump makes a new node, and for a moment there is none.
	var enemy := _enemy(Vector3(0, 0, -1000))
	_order(LedWings.Order.ATTACK, 0, enemy)
	var data := me.serialize()
	me.current_ship.free()
	pilots[0].current_ship.detected_ships.append(enemy)
	wings.check(5.0)
	assert_eq(Engagement.pick_target(pilots[0]), enemy)
	me = _fly(data, system, Vector3.ZERO)
	wings.check(5.0)
	assert_eq(w.order_of(pilots[0].pilot_id), LedWings.Order.ATTACK)


func test_covering_a_leader_who_docked_is_guarding_the_station() -> void:
	_order(LedWings.Order.COVER)
	var data := me.serialize()
	var ship := me.current_ship
	me.free()
	me = base.spawn_crew(data)
	ship.free()
	wings.check(0.5)
	var enemy := _enemy(Vector3(0, 0, 28_000), true)
	base.detected_ships.append(enemy)
	pilots[0].current_ship.place(Transform3D(Basis(), Vector3(0, 0, 25_000)))
	assert_eq(Engagement.pick_target(pilots[0]), enemy)


func test_holding_near_a_station_keeps_out_of_its_lane() -> void:
	var way := BayApproach.to(base, Vector3(0, 0, 25_000))
	me.current_ship.place(Transform3D(Basis(), way[0]))
	_order(LedWings.Order.HOLD_HERE)
	assert_eq(w.given_to(pilots[0].pilot_id).target_id, base.ship_id)
	assert_false(w.given_to(pilots[0].pilot_id).has_target(), "not a target to lose")


func test_places_over_a_covered_ship_are_nobody_elses() -> void:
	for place in 9:
		for other in 9:
			assert_gt(Formation.offset(Formation.UPPER + place, 20.0).distance_to(Formation.offset(other, 20.0)), 100.0)
