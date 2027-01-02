extends GutTest
## Wing missions for players, slice 7 (#116; owner, 2026-12-30): what is offered and when, who may lead
## or join, what it pays, and who leads once the leader is lost (WingMissions). Flown:
## test_wing_missions_flight.gd. Kept over a restart: test_wing_missions_save.gd.

const Build := preload("res://tests/unit/build.gd")
const LADDER := ["Crewman", "Ensign", "Lieutenant", "Lieutenant Commander", "Commander"]
const ENSIGN := 1
const LIEUTENANT := 2

var galaxy: Galaxy
var wings: LedWings
var missions: WingMissions
var board: ObjectiveBoard
var system: System
var ef: Faction
var raiders: Faction
var base: Ship
var _saved_tick: int


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = 1000
	galaxy = Build.galaxy(self)
	galaxy.active_galaxy = true
	wings = galaxy.led_wings
	missions = wings.missions
	board = galaxy.state.objectives
	system = Build.system(galaxy, "Here")
	ef = _faction("Earthforce", 3)
	raiders = _faction("Raiders", 0)
	galaxy.factions.set_score(ef, raiders, -30)
	base = Build.station(galaxy, system, "Base", ef)
	for i in 12:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = Build.STARFURY
		(base.get_component(ShipStorage) as ShipStorage).stored().append(r)
	galaxy.state.economy.ledger.mint(galaxy.state.economy.treasury(ef), 10_000, "test")


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _faction(title: String, mission_pilots: int) -> Faction:
	var f := galaxy.factions.create(title, true)
	f.ranks = PackedStringArray(LADDER)
	f.doctrine = FactionDoctrine.new()
	f.merit_rules = MeritRules.new()
	f.merit_rules.ranks = {"Ensign": 100, "Lieutenant": 300} as Dictionary[String, int]
	f.wing_rules = WingRules.new()
	f.wing_rules.pilots = {"Lieutenant": 3, "Lieutenant Commander": 5} as Dictionary[String, int]
	f.wing_rules.mission_pilots = mission_pilots
	return f


func _pilots(count: int, rank := ENSIGN) -> Array[Character]:
	var out: Array[Character] = []
	for i in count:
		var c := Build.npc(galaxy, base, "Pilot %d" % galaxy.ids.next_pilot(), rank)
		_based(c)
		out.append(c)
	return out


func _based(c: Character) -> void:
	galaxy.state.air_groups.add(base.ship_id, "Alpha", c.pilot_id)
	galaxy.state.air_groups.tag(c)


## This machine's player, out flying 5 km off the base.
func _me(rank := LIEUTENANT) -> Character:
	var c := Build.player(galaxy, Build.starfury(galaxy, system, ef, Vector3(0, 0, 5000)), "Anna", rank)
	_based(c)
	return c


## Another player, on no connection here, out flying.
func _other(who: String, rank := 0, player_id := 77, side := ef, home := true) -> Character:
	var ship := Build.starfury(galaxy, system, side, Vector3(300.0 * player_id, 0, 5000))
	var c := ship.spawn_crew(Character.pilot_data(who, side.faction_id, 1, galaxy.ids.next_pilot(), player_id, rank))
	if c.current_console == null:
		ShipLaunch.helm_console(ship).occupy(c)
	if home:
		_based(c)
	return c


## [param pilot], aboard the base, is out in a fighter now.
func _put_out(pilot: Character) -> Character:
	var data := pilot.serialize()
	pilot.free()
	var ship := Build.starfury(galaxy, system, ef, Vector3(1000.0 * data.pilot_id, 0, 9000))
	var c := ship.spawn_crew(data)
	if c.current_console == null:
		ShipLaunch.helm_console(ship).occupy(c)
	return c


## [param c], out flying, is back aboard the base.
func _dock(c: Character) -> Character:
	var data := c.serialize()
	var ship := c.current_ship
	c.free()
	ship.free()
	return base.spawn_crew(data)


func _wing() -> LedWing:
	return galaxy.state.led_wings.values()[0] if galaxy.state.led_wings else null


## [param seconds] of game time go by, looked at every half second.
func _go_by(seconds: float) -> void:
	for i in roundi(seconds * 2.0):
		NetworkTime._tick += 30
		wings.check(0.5)


func _merit(c: Character) -> int:
	return galaxy.merit.status_of(c).total


func _wallet(c: Character) -> int:
	return galaxy.state.economy.wallet_of(c).balance


func _treasury() -> int:
	return galaxy.state.economy.treasury(ef).balance


func _who(id: int) -> Character:
	return galaxy.zones.character_by_pilot_id(id)


func _threat() -> void:
	ef.contact_memory[999] = {"system": "Here"}


## A cargo ship of the base's on its way out, and its run.
func _cargo_ship(at := Vector3(2000, 0, 5000)) -> Objective:
	var shuttle := Build.starfury(galaxy, system, ef, at)
	shuttle.name = "Mule"
	var pilot := Build.npc(galaxy, shuttle, "Hauler")
	var other := Build.station(galaxy, system, "Market", ef, Vector3(90_000, 0, 0))
	return board.assign(Objective.Type.CARGO_RUN, 0, pilot.pilot_id, ef.faction_id, {
		"from_id": base.ship_id, "from_system": "Here", "to_id": other.ship_id, "to_system": "Here",
		"anchor_ship_id": base.ship_id, "system": "Here", "good": &"b5:food", "units": 1,
		"craft_id": shuttle.ship_id, "step": CargoRun.Step.SELL, "sold": 0, "spent": 0, "earned": 0}, "Carry food")


func _ship(id: int) -> Ship:
	return EscortDuty.ship_anywhere(galaxy, id)


# What is offered ------------------------------------------------------------------

func _offered(kind: String) -> Array[Objective]:
	return board.all().filter(func(o: Objective) -> bool: return WingMissions.is_kind(o, kind))


func test_a_patrol_is_offered_only_while_the_threat_is_raised() -> void:
	WingMissions.keep_offered(galaxy, base)
	assert_eq(_offered(WingMissions.PATROL).size(), 0)
	_threat()
	WingMissions.keep_offered(galaxy, base)
	WingMissions.keep_offered(galaxy, base)
	assert_eq(_offered(WingMissions.PATROL).size(), 1, "one at a time")
	ef.contact_memory.clear()
	wings.check(0.5)
	assert_eq(_offered(WingMissions.PATROL).size(), 0, "withdrawn: nobody had taken it")


func test_a_patrol_taken_goes_on_when_the_threat_is_gone() -> void:
	_threat()
	WingMissions.keep_offered(galaxy, base)
	assert_eq(missions.take(_me(), _offered(WingMissions.PATROL)[0]), "")
	ef.contact_memory.clear()
	_go_by(60.0)
	assert_not_null(_wing())
	_threat()
	WingMissions.keep_offered(galaxy, base)
	assert_eq(_offered(WingMissions.PATROL).size(), 1, "no second while it is flown")


func test_an_escort_is_offered_once_for_a_cargo_ship_that_leaves() -> void:
	var run := _cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	WingMissions.keep_offered(galaxy, base)
	var offered := _offered(WingMissions.ESCORT)
	assert_eq(offered.size(), 1)
	assert_string_contains(offered[0].description, "Mule")
	board.cancel(offered[0].id)
	WingMissions.keep_offered(galaxy, base)
	assert_eq(_offered(WingMissions.ESCORT).size(), 0, "each once")
	board.cancel(run.id)


func test_a_cargo_ship_on_its_way_home_gets_none() -> void:
	board.set_params(_cargo_ship().id, {"step": CargoRun.Step.HOME})
	WingMissions.keep_offered(galaxy, base)
	assert_eq(_offered(WingMissions.ESCORT).size(), 0)


func test_an_escort_nobody_took_goes_with_its_cargo_ship() -> void:
	var run := _cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	wings.check(0.5)
	assert_eq(_offered(WingMissions.ESCORT).size(), 1)
	_ship(run.params.craft_id).free()
	wings.check(0.5)
	assert_eq(_offered(WingMissions.ESCORT).size(), 0)


func test_a_side_without_missions_offers_none() -> void:
	ef.wing_rules.mission_pilots = 0
	_threat()
	_cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	assert_eq(_offered(WingMissions.PATROL).size() + _offered(WingMissions.ESCORT).size(), 0)


# Who may lead ------------------------------------------------------------------

func test_a_lieutenant_leads_with_three_pilots() -> void:
	_pilots(6)
	var me := _me()
	var mission := WingMissions.offer_patrol(galaxy, base)
	assert_has(galaxy.replicator.relevant_for(me), mission)
	assert_eq(galaxy.replicator.claim_for_peer(1, mission.id), "")
	assert_eq(_wing().leader_pilot_id, me.pilot_id)
	assert_eq(_wing().objective_id, mission.id)
	assert_eq(_wing().members.size(), 3)
	assert_eq(wings.order_of(_wing()).claims, _wing().members)
	assert_has(mission.claims, me.pilot_id)
	assert_string_contains(wings.give_order(me, LedWings.Order.ENGAGE_AT_WILL), "engages at will")


func test_a_higher_rank_gets_no_more_than_three() -> void:
	_pilots(6)
	missions.take(_me(LIEUTENANT + 1), WingMissions.offer_patrol(galaxy, base))
	assert_eq(_wing().members.size(), 3)


func test_fewer_come_or_none() -> void:
	_pilots(1)
	var me := _me()
	var mission := WingMissions.offer_patrol(galaxy, base)
	assert_eq(missions.take(me, mission), "")
	assert_eq(_wing().members.size(), 1)
	wings.give_order(me, LedWings.Order.RETURN_TO_BASE)
	assert_true(mission.is_closed(), "sent home, it is off")
	_who(wings_pilot()).free()
	assert_eq(missions.take(me, WingMissions.offer_patrol(galaxy, base)), "", "alone")
	_go_by(10.0)
	assert_not_null(_wing(), "goes on with nobody but its leader")


func wings_pilot() -> int:
	for c in base.get_crew():
		if not c.is_player():
			return c.pilot_id
	return 0


func test_too_low_a_rank_sees_it_but_cant_take_it() -> void:
	var me := _me(ENSIGN)
	var mission := WingMissions.offer_patrol(galaxy, base)
	assert_has(galaxy.replicator.relevant_for(me), mission)
	assert_ne(galaxy.replicator.claim_for_peer(1, mission.id), "")
	assert_string_contains(missions.take(me, mission), "Lieutenant")
	assert_null(_wing())
	assert_eq(mission.claims.size(), 0)


func test_only_those_based_there_lead() -> void:
	var guest := _other("Ben", LIEUTENANT, 77, ef, false)
	var mission := WingMissions.offer_patrol(galaxy, base)
	assert_does_not_have(galaxy.replicator.relevant_for(guest), mission)
	assert_ne(missions.take(guest, mission), "")
	assert_null(_wing())


func test_npcs_dont_take_it() -> void:
	var c := _pilots(1, LIEUTENANT)[0]
	var mission := WingMissions.offer_patrol(galaxy, base)
	assert_false(CrewOrders.can_do(c, mission))
	assert_ne(board.claim(mission.id, c.pilot_id, ef, galaxy.factions, base.ship_id), "")


func test_a_treasury_that_cant_pay_sends_nobody() -> void:
	_pilots(3)
	var me := _me()
	galaxy.state.economy.ledger.sink(galaxy.state.economy.treasury(ef), 9_601, "test")
	var mission := WingMissions.offer_patrol(galaxy, base)
	assert_string_contains(missions.take(me, mission), "can't pay")
	assert_eq(mission.claims.size(), 0)
	assert_null(_wing())


func test_not_with_another_objective_or_wing() -> void:
	_pilots(6)
	var me := _me()
	var mission := WingMissions.offer_patrol(galaxy, base)
	wings.summon(me)
	assert_string_contains(missions.take(me, mission), "already")
	wings.give_order(me, LedWings.Order.RETURN_TO_BASE)
	var patrol := CommanderPatrol.keep_player_patrol_posted(board, base, 20_000.0)
	assert_eq(galaxy.replicator.claim_for_peer(1, patrol.id), "")
	assert_ne(missions.take(me, mission), "")
	assert_null(_wing())


func test_a_cargo_ship_gone_since_is_refused() -> void:
	var run := _cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	_ship(run.params.craft_id).free()
	assert_ne(missions.take(_me(), _offered(WingMissions.ESCORT)[0]), "")
	assert_null(_wing())


# Joining ------------------------------------------------------------------

func test_any_rank_joins_on_top_from_any_base_of_the_side() -> void:
	_pilots(3)
	var friend := _other("Ben", 0, 77, ef, false)
	var mission := WingMissions.offer_patrol(galaxy, base)
	missions.take(_me(), mission)
	assert_has(galaxy.replicator.relevant_for(friend), mission)
	assert_eq(missions.take(friend, mission), "")
	assert_eq(_wing().members.size(), 4)
	assert_has(mission.claims, friend.pilot_id)
	assert_eq(_wing().leader_pilot_id, _who(mission.claims[0]).pilot_id)


func test_another_side_neither_sees_nor_joins_it() -> void:
	var mission := WingMissions.offer_patrol(galaxy, base)
	missions.take(_me(), mission)
	var spy := _other("Spy", LIEUTENANT, 78, raiders, false)
	spy.cover_faction_id = ef.faction_id
	assert_does_not_have(galaxy.replicator.relevant_for(spy), mission)
	assert_ne(missions.take(spy, mission), "")
	assert_does_not_have(_wing().members, spy.pilot_id)


func test_another_side_hears_the_same_as_for_one_that_isnt_there() -> void:
	# This machine's player, to go the whole way a client's request does.
	var spy := Build.player(galaxy, Build.starfury(galaxy, system, raiders, Vector3(0, 0, 5000)), "Spy", LIEUTENANT)
	var mission := WingMissions.offer_patrol(galaxy, base)
	var made_up := galaxy.replicator.claim_for_peer(1, mission.id + 1000)
	assert_eq(galaxy.replicator.claim_for_peer(1, mission.id).replace(str(mission.id), ""),
			made_up.replace(str(mission.id + 1000), ""), "nobody leads it")
	var unled := missions.take(spy, mission)
	missions.take(_other("Ben", LIEUTENANT), mission)
	assert_true(mission.is_led())
	assert_eq(galaxy.replicator.claim_for_peer(1, mission.id).replace(str(mission.id), ""),
			made_up.replace(str(mission.id + 1000), ""), "somebody does")
	assert_eq(missions.take(spy, mission), missions.take(spy, null))
	assert_eq(unled, missions.take(spy, null))


func test_joining_by_name_is_the_same() -> void:
	var friend := _other("Ben")
	var mission := WingMissions.offer_patrol(galaxy, base)
	missions.take(_me(), mission)
	wings.join(friend, "Anna")
	assert_has(mission.claims, friend.pilot_id)
	wings.leave(friend)
	assert_does_not_have(mission.claims, friend.pilot_id)
	assert_does_not_have(_wing().members, friend.pilot_id)


func test_dropping_it_leaves_the_wing() -> void:
	var me := _me(0)
	var boss := _other("Ben", LIEUTENANT)
	var mission := WingMissions.offer_patrol(galaxy, base)
	missions.take(boss, mission)
	assert_eq(galaxy.replicator.claim_for_peer(1, mission.id), "")
	assert_has(_wing().members, me.pilot_id)
	galaxy.replicator.release_for_peer(1, mission.id)
	assert_does_not_have(_wing().members, me.pilot_id)
	assert_false(mission.is_closed())


# Completion and pay ------------------------------------------------------------------

func test_a_patrol_is_over_after_ten_minutes_in_flight() -> void:
	var pilots := _pilots(3)
	var me := _me()
	var friend := _other("Ben")
	var mission := WingMissions.offer_patrol(galaxy, base)
	missions.take(me, mission)
	missions.take(friend, mission)
	for p in pilots:
		_put_out(p)
	_go_by(590.0)
	assert_eq(_merit(me), 0)
	assert_false(mission.is_closed())
	_go_by(11.0)
	assert_eq(mission.state, Objective.State.COMPLETED)
	assert_null(_wing())
	assert_eq(_merit(me), 30)
	assert_eq(_merit(friend), 20)
	assert_eq(_wallet(me), 200)
	assert_eq(_wallet(friend), 200)
	assert_eq(_treasury(), 10_000 - 600 - 400, "three pilots and two players, 5 minutes twice")
	assert_true(galaxy.patrol_shifts.must_dock(me), "as after any patrol")
	assert_ne(missions.take(me, WingMissions.offer_patrol(galaxy, base)), "")


func test_npcs_out_before_their_leader_cost_no_more() -> void:
	# Their 5 minutes ran from their own launch, so a third wage fell due just before the end.
	for wait: float in [0.0, 30.0, 110.0]:
		_pilots(3)
		var me := _dock(_me())
		base.ready_room().occupy(me)
		var mission := WingMissions.offer_patrol(galaxy, base)
		assert_eq(missions.take(me, mission), "")
		var before := _treasury()
		for id: int in _wing().members.duplicate():
			_put_out(_who(id))
		_go_by(wait)
		me = _put_out(me)
		_go_by(602.0)
		assert_eq(mission.state, Objective.State.COMPLETED)
		assert_eq(before - _treasury(), 800, "three pilots and a player, 5 minutes twice, %d s ahead" % wait)
		galaxy.patrol_shifts._to_dock.clear()
		for ship in system.get_ships():
			if ship != base:
				ship.free()


func test_the_time_counts_from_the_leaders_launch() -> void:
	var me := _dock(_me())
	base.ready_room().occupy(me)
	var mission := WingMissions.offer_patrol(galaxy, base)
	assert_eq(missions.take(me, mission), "")
	_go_by(60.0)
	assert_false(mission.params.has("started"))
	_put_out(me)
	_go_by(1.5)  # The first look starts it.
	assert_eq(missions.seconds_left(mission), 600 - 1)


func test_who_comes_late_is_paid_but_earns_no_merit() -> void:
	var mission := WingMissions.offer_patrol(galaxy, base)
	missions.take(_me(), mission)
	_go_by(400.0)
	var late := _other("Ben")
	missions.take(late, mission)
	_go_by(201.0)
	assert_true(mission.is_closed())
	assert_eq(_merit(late), 0)
	assert_eq(_wallet(late), 100)


func test_who_isnt_there_at_the_end_earns_none() -> void:
	var mission := WingMissions.offer_patrol(galaxy, base)
	missions.take(_me(), mission)
	var home := _other("Ben")
	var far := _other("Cleo", 0, 78)
	missions.take(home, mission)
	missions.take(far, mission)
	_go_by(590.0)
	home = _dock(home)
	far.current_ship.place(Transform3D(Basis(), Vector3(0, 0, 80_000)))
	_go_by(11.0)
	assert_true(mission.is_closed())
	assert_eq(_merit(home), 0)
	assert_eq(_merit(far), 0)


func test_a_treasury_that_runs_dry_ends_it() -> void:
	var me := _me()
	var mission := WingMissions.offer_patrol(galaxy, base)
	missions.take(me, mission)
	galaxy.state.economy.ledger.sink(galaxy.state.economy.treasury(ef), 9_950, "test")
	_go_by(301.0)
	assert_eq(mission.state, Objective.State.CANCELLED)
	assert_null(_wing())
	assert_eq(_wallet(me), 0)


func test_an_escort_is_over_when_its_cargo_ship_docks() -> void:
	_pilots(3)
	var me := _me()
	var run := _cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	var mission := _offered(WingMissions.ESCORT)[0]
	assert_eq(missions.take(me, mission), "")
	_go_by(700.0)
	assert_false(mission.is_closed(), "however long")
	missions.docked(_ship(run.params.craft_id), _ship(run.params.to_id))
	assert_eq(mission.state, Objective.State.COMPLETED)
	assert_eq(_merit(me), 30)
	assert_null(_wing())
	assert_false(galaxy.patrol_shifts.must_dock(me))


func test_an_escort_whose_cargo_ship_turns_back_earns_nothing() -> void:
	# Out of the gate and home again within seconds, it paid 30 merit.
	var me := _me()
	var run := _cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	var mission := _offered(WingMissions.ESCORT)[0]
	missions.take(me, mission)
	_go_by(5.0)
	missions.docked(_ship(run.params.craft_id), base)
	assert_eq(mission.state, Objective.State.CANCELLED)
	assert_null(_wing())
	assert_eq(_merit(me), 0)


func test_far_from_the_cargo_ship_an_escort_earns_nothing() -> void:
	var me := _me()
	var run := _cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	missions.take(me, _offered(WingMissions.ESCORT)[0])
	_go_by(10.0)
	me.current_ship.place(Transform3D(Basis(), Vector3(0, 0, 45_000)))
	missions.docked(_ship(run.params.craft_id), _ship(run.params.to_id))
	assert_eq(_merit(me), 0)


func test_an_escort_whose_cargo_ship_is_destroyed_has_failed() -> void:
	var me := _me()
	var run := _cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	var mission := _offered(WingMissions.ESCORT)[0]
	missions.take(me, mission)
	_go_by(10.0)
	_ship(run.params.craft_id).health = 0
	assert_eq(mission.state, Objective.State.CANCELLED)
	assert_null(_wing())
	assert_eq(_merit(me), 0)


# The leader is lost ------------------------------------------------------------------

## A mission led by Anna, with [param others] in it.
func _led(others: Array[Character]) -> Objective:
	var mission := WingMissions.offer_patrol(galaxy, base)
	assert_eq(missions.take(_me(), mission), "")
	for c in others:
		assert_eq(missions.take(c, mission), "")
	_go_by(1.0)
	return mission


func test_shot_down_the_highest_rank_of_lieutenant_or_above_leads() -> void:
	var ben := _other("Ben", LIEUTENANT)
	var cleo := _other("Cleo", LIEUTENANT + 1, 78)
	var mission := _led([_other("Dan", ENSIGN, 79), ben, cleo])
	var anna := _who(_wing().leader_pilot_id)
	var id := anna.pilot_id
	anna.current_ship.health = 0
	assert_eq(_wing().leader_pilot_id, cleo.pilot_id)
	assert_false(mission.is_closed())
	assert_does_not_have(_wing().members, cleo.pilot_id)
	assert_has(_wing().members, id, "still in it, and may come back")
	assert_string_contains(mission.params.leader, "Cleo")
	assert_string_contains(wings.give_order(cleo, LedWings.Order.FORM_UP), "forms up")


func test_away_for_two_minutes_somebody_else_leads() -> void:
	var ben := _other("Ben", LIEUTENANT)
	var mission := _led([ben])
	var anna := _who(_wing().leader_pilot_id)
	anna.pilot_disconnected()
	_go_by(118.0)
	assert_eq(_wing().leader_pilot_id, anna.pilot_id)
	_go_by(3.0)
	assert_eq(_wing().leader_pilot_id, ben.pilot_id)
	assert_has(_wing().members, anna.pilot_id)
	anna.player_connected = true
	_go_by(1.0)
	assert_has(mission.claims, anna.pilot_id, "back, it is their objective again")
	assert_eq(_wing().leader_pilot_id, ben.pilot_id, "who keeps the lead")


func test_docked_for_two_minutes_somebody_else_leads() -> void:
	var ben := _other("Ben", LIEUTENANT)
	_led([ben])
	_dock(_who(_wing().leader_pilot_id))
	_go_by(121.0)
	assert_eq(_wing().leader_pilot_id, ben.pilot_id)


func test_a_player_comes_before_an_npc_of_the_same_rank() -> void:
	var out := _put_out(_pilots(1, LIEUTENANT)[0])
	var mission := WingMissions.offer_patrol(galaxy, base)
	var anna := _me()
	var spare := out.current_ship
	_dock_npc(out)
	missions.take(anna, mission)
	var npc := _put_out(_who(_wing().members[0]))
	var ben := _other("Ben", LIEUTENANT)
	missions.take(ben, mission)
	_go_by(1.0)
	anna.current_ship.health = 0
	assert_eq(_wing().leader_pilot_id, ben.pilot_id)
	assert_has(_wing().members, npc.pilot_id)
	assert_false(is_instance_valid(spare))


func _dock_npc(c: Character) -> void:
	_dock(c)


func test_a_player_who_may_lead_comes_before_an_npc_of_any_rank() -> void:
	# The NPC of the higher rank led first, for half a second.
	_pilots(1, LIEUTENANT + 1)
	var mission := WingMissions.offer_patrol(galaxy, base)
	var anna := _me(LIEUTENANT + 1)
	missions.take(anna, mission)
	_put_out(_who(_wing().members[0]))
	var ben := _other("Ben", LIEUTENANT)
	missions.take(ben, mission)
	_go_by(1.0)
	anna.current_ship.health = 0
	assert_eq(_wing().leader_pilot_id, ben.pilot_id)
	_go_by(5.0)
	assert_eq(_wing().leader_pilot_id, ben.pilot_id)


func test_an_npc_lieutenant_comes_before_a_player_of_lower_rank() -> void:
	_pilots(1, LIEUTENANT)
	var mission := WingMissions.offer_patrol(galaxy, base)
	var anna := _me()
	missions.take(anna, mission)
	var npc := _put_out(_who(_wing().members[0]))
	missions.take(_other("Ben", ENSIGN), mission)
	_go_by(1.0)
	anna.current_ship.health = 0
	assert_eq(_wing().leader_pilot_id, npc.pilot_id)
	assert_has(wings.order_of(_wing()).claims, npc.pilot_id, "still one of the base's pilots, and paid")


func test_with_nobody_qualified_a_player_of_the_highest_rank_leads_for_now() -> void:
	_pilots(1)
	var mission := WingMissions.offer_patrol(galaxy, base)
	var anna := _me()
	missions.take(anna, mission)
	_put_out(_who(_wing().members[0]))
	var ensigns := [_other("Ben", ENSIGN), _other("Cleo", ENSIGN, 78)]
	for c: Character in ensigns + [_other("Dan", 0, 79)]:
		missions.take(c, mission)
	_go_by(1.0)
	anna.current_ship.health = 0
	var acting := _wing().leader_pilot_id
	assert_has(ensigns.map(func(c: Character) -> int: return c.pilot_id), acting)
	var boss := _other("Eve", LIEUTENANT, 80)
	missions.take(boss, mission)
	_go_by(1.0)
	assert_eq(_wing().leader_pilot_id, boss.pilot_id, "somebody qualified is there now")
	assert_has(_wing().members, acting)


func test_with_no_players_an_npc_leads_and_the_patrol_is_flown() -> void:
	_pilots(2)
	var mission := WingMissions.offer_patrol(galaxy, base)
	var anna := _me()
	missions.take(anna, mission)
	for id: int in _wing().members.duplicate():
		_put_out(_who(id))
	_go_by(200.0)
	anna.current_ship.health = 0
	var lead := _who(_wing().leader_pilot_id)
	assert_false(lead.is_player())
	assert_eq(_wing().order_of(_wing().members[0]), LedWings.Order.ENGAGE_AT_WILL)
	assert_true(missions.leads_patrol(lead))
	_go_by(401.0)
	assert_eq(mission.state, Objective.State.COMPLETED)


func test_an_npc_leading_an_escort_has_all_beside_the_cargo_ship() -> void:
	_pilots(2)
	var run := _cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	var anna := _me()
	missions.take(anna, _offered(WingMissions.ESCORT)[0])
	for id: int in _wing().members.duplicate():
		_put_out(_who(id))
	_go_by(1.0)
	anna.current_ship.health = 0
	_go_by(1.0)
	assert_eq(int(wings.order_of(_wing()).params.charge_id), int(run.params.craft_id))
	assert_false(missions.leads_patrol(_who(_wing().leader_pilot_id)))


func test_with_nobody_left_it_has_failed() -> void:
	var mission := _led([])
	_who(_wing().leader_pilot_id).current_ship.health = 0
	assert_null(_wing())
	assert_eq(mission.state, Objective.State.CANCELLED)


func test_a_leader_who_gives_it_up_hands_over_at_once() -> void:
	var ben := _other("Ben", LIEUTENANT)
	var mission := _led([ben])
	galaxy.replicator.release_for_peer(1, mission.id)
	assert_eq(_wing().leader_pilot_id, ben.pilot_id)
	assert_eq(_wing().members.size(), 0)


func test_the_leaders_merit_is_split_by_how_long_each_led() -> void:
	var ben := _other("Ben", LIEUTENANT)
	var mission := _led([ben])
	var anna := _who(_wing().leader_pilot_id)
	_go_by(119.0)  # Two minutes with the first second.
	anna = _dock(anna)
	_go_by(120.0)
	assert_eq(_wing().leader_pilot_id, ben.pilot_id)
	_go_by(361.0)
	assert_true(mission.is_closed())
	# 120 s and 360 s: what nobody led, while she was away, counts for neither.
	assert_eq(_merit(ben), 27, "20 and 7.5")
	assert_eq(_merit(anna), 2, "2.5: aboard the base at the end, but she did lead")


## After a restart its leader isn't in the world: the mission passes on, and isn't theirs when they return.
func test_a_leader_who_never_comes_back_holds_no_claim() -> void:
	var bob := _other("Bob", LIEUTENANT)
	var mission := _led([bob])
	var w := _wing()
	var id := w.leader_pilot_id
	_who(id).free()
	_go_by(121)
	assert_eq(w.leader_pilot_id, bob.pilot_id)
	assert_does_not_have(mission.claims, id)
	assert_does_not_have(mission.params.players, id)


func test_dropped_before_its_npcs_are_out_one_of_them_leads() -> void:
	var pilots := _pilots(3)
	var me := _me()
	var mission := WingMissions.offer_patrol(galaxy, base)
	assert_eq(missions.take(me, mission), "")
	missions.drop(me, mission)
	assert_false(mission.is_closed(), "a slip of the hand doesn't call it off for everyone")
	assert_has(pilots.map(func(c: Character) -> int: return c.pilot_id), _wing().leader_pilot_id)
	assert_eq(missions.take(me, mission), "", "and they can think again")
	_go_by(1)
	assert_eq(_wing().leader_pilot_id, me.pilot_id)


func test_an_escort_nobody_set_out_on_is_offered_again() -> void:
	_cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	var me := _me()
	missions.drop(me, _take_escort(me))
	assert_null(_wing())
	WingMissions.keep_offered(galaxy, base)
	assert_eq(_offered(WingMissions.ESCORT).size(), 1)


func _take_escort(me: Character) -> Objective:
	var mission := _offered(WingMissions.ESCORT)[0]
	assert_eq(missions.take(me, mission), "")
	return mission


func test_one_cargo_ship_has_one_escort() -> void:
	var run := _cargo_ship()
	assert_not_null(WingMissions.offer_escort(galaxy, base, run))
	assert_null(WingMissions.offer_escort(galaxy, base, run))


func test_who_has_only_just_joined_isnt_paid() -> void:
	var mission := _led([])
	_go_by(298)
	var bob := _other("Bob")
	assert_eq(missions.take(bob, mission), "")
	var before := _wallet(bob)
	_go_by(4)
	assert_eq(_wallet(bob), before)


func test_a_summoned_wing_still_goes_home_with_its_leader_lost() -> void:
	_pilots(3)
	var me := _me()
	wings.summon(me)
	wings.join(_other("Ben", LIEUTENANT), "Anna")
	me.current_ship.health = 0
	assert_null(_wing())


# The rules ------------------------------------------------------------------

func test_the_scenarios_numbers() -> void:
	for id: StringName in [&"b5:sandbox", &"b5:testbox"]:
		var factions := ScenarioLoader.build_factions(load(Content.path_of(id)))
		var b5 := factions.find_by_name("Babylon 5")
		assert_eq(b5.wing_rules.mission_pilots, 3, id)
		assert_eq([b5.merit_rules.mission, b5.merit_rules.mission_leader], [20, 10], id)
	var sandbox := ScenarioLoader.build_factions(load(Content.path_of(&"b5:sandbox")))
	assert_eq(sandbox.find_by_name("Raiders").wing_rules.mission_pilots, 0, "raids are theirs (slice 9)")
	assert_false(sandbox.find_by_name("Earthforce").wing_rules.leader_pays)


func test_the_panel_offers_to_lead_or_join() -> void:
	var me := _me()
	var mission := WingMissions.offer_patrol(galaxy, base)
	var panel := ObjectivesPanel.new()
	add_child_autofree(panel)
	panel.refresh(board, me, galaxy.factions)
	assert_eq(_button(panel), "Lead")
	missions.take(_other("Ben", LIEUTENANT), mission)
	panel.refresh(board, me, galaxy.factions)
	assert_eq(_button(panel), "Join")
	assert_string_contains(_text_of(panel), "Ben")
	missions.take(me, mission)
	panel.refresh(board, me, galaxy.factions)
	assert_eq(_button(panel), "Drop")


func _button(panel: Node) -> String:
	var all := panel.find_children("*", "Button", true, false)
	return (all[0] as Button).text if all.size() == 1 else "%d buttons" % all.size()


func _text_of(panel: Node) -> String:
	return " ".join(panel.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))


func test_the_panel_marks_wing_missions_only() -> void:
	var anna := _other("Anna", LIEUTENANT)
	WingMissions.offer_patrol(galaxy, base)
	board.post(Objective.Type.PATROL, 0, ef.faction_id, 16,
			{"players_only": true, "anchor_ship_id": base.ship_id, "system": "Here"}, "Patrol within 20 km")
	var panel := ObjectivesPanel.new()
	add_child_autofree(panel)
	panel.refresh(board, anna, galaxy.factions)
	var texts := panel.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)
	# A machine without such an emoji (some CI images) shows none, not an empty box.
	var mark := ObjectivesPanel.WING + " " if ObjectivesPanel.can_draw(ObjectivesPanel.WING, panel.get_theme_font(&"font", &"Label")) else ""
	assert_has(texts, mark + "Wing patrol round Base (needs a leader)")
	assert_has(texts, "Patrol within 20 km (0 flying)")


func test_an_emoji_no_font_has_cant_be_drawn() -> void:
	assert_true(ObjectivesPanel.can_draw("W", ThemeDB.fallback_font))
	assert_false(ObjectivesPanel.can_draw(String.chr(0x10FFFD), ThemeDB.fallback_font), "a private character")


func test_the_panel_shows_every_rank_what_needs_a_leader() -> void:
	var ben := _other("Ben", ENSIGN)
	var mission := WingMissions.offer_patrol(galaxy, base)
	var panel := ObjectivesPanel.new()
	add_child_autofree(panel)
	panel.refresh(board, ben, galaxy.factions)
	assert_string_contains(_text_of(panel), "Wing patrol round Base (needs a Lieutenant)")
	assert_eq(panel.find_children("*", "Button", true, false).size(), 0, "he can't lead it")
	assert_has(galaxy.replicator.relevant_for(ben), mission, "the server sends it to him too")
	ben.rank = LIEUTENANT
	panel.refresh(board, ben, galaxy.factions)
	assert_eq(_button(panel), "Lead", "promoted with the panel open")
	ben.rank = ENSIGN
	panel.refresh(board, ben, galaxy.factions)
	assert_eq(panel.find_children("*", "Button", true, false).size(), 0)
	assert_ne(missions.take(ben, mission), "", "nor by asking the server himself")
	missions.take(_other("Anna", LIEUTENANT), mission)
	panel.refresh(board, ben, galaxy.factions)
	assert_eq(_button(panel), "Join")
