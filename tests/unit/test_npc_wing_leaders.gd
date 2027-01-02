extends GutTest
## NPC wing leaders (#117; owner, 2026-12-30 and 2027-01-01): who takes a wing mission and when
## (WingMissions.take_as_npc), when such a wing goes instead of ordinary escorts (sends_wing), and the
## orders its leader gives (WingLeader, through its tree). Flown: test_npc_wing_leaders_flight.gd.

const Build := preload("res://tests/unit/build.gd")
const LADDER := ["Crewman", "Ensign", "Lieutenant", "Lieutenant Commander"]
const ENSIGN := 1
const LIEUTENANT := 2
const LEAD := "res://ai/trees/lead_wing.tres"
const TAKE := "res://ai/trees/take_orders.tres"

var galaxy: Galaxy
var wings: LedWings
var missions: WingMissions
var board: ObjectiveBoard
var system: System
var ef: Faction
var raiders: Faction
var base: Ship
var _saved_tick: int
var _brain: TreeRunner  # The leader's: its tasks remember, as in the game.


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_brain = null
	NetworkTime._tick = 1000
	galaxy = Build.galaxy(self)
	galaxy.active_galaxy = true
	wings = galaxy.led_wings
	missions = wings.missions
	board = galaxy.state.objectives
	system = Build.system(galaxy, "Here")
	ef = _faction("Earthforce")
	raiders = _faction("Raiders")
	galaxy.factions.set_score(ef, raiders, -30)
	base = Build.station(galaxy, system, "Base", ef)
	_stock(12)
	galaxy.state.economy.ledger.mint(galaxy.state.economy.treasury(ef), 10_000, "test")


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _faction(title: String) -> Faction:
	var f := galaxy.factions.create(title, true)
	f.ranks = PackedStringArray(LADDER)
	f.doctrine = FactionDoctrine.new()
	f.doctrine.escort_fighters = 2
	f.doctrine.retreat_when_hull_percent = 0.25
	f.wing_rules = WingRules.new()
	f.wing_rules.pilots = {"Lieutenant": 3} as Dictionary[String, int]
	f.wing_rules.mission_pilots = 3
	return f


func _stock(count: int) -> void:
	var stored := (base.get_component(ShipStorage) as ShipStorage).stored()
	stored.clear()
	for i in count:
		var r := ObjectRecord.new()
		r.kind = &"ship"
		r.content_id = Build.STARFURY
		stored.append(r)


func _based(c: Character) -> Character:
	galaxy.state.air_groups.add(base.ship_id, "Alpha", c.pilot_id)
	galaxy.state.air_groups.tag(c)
	return c


func _pilots(count: int, rank := ENSIGN) -> Array[Character]:
	var out: Array[Character] = []
	for i in count:
		out.append(_based(Build.npc(galaxy, base, "Pilot %d" % galaxy.ids.next_pilot(), rank)))
	return out


func _commander(rank := LIEUTENANT) -> Character:
	var c := _pilots(1, rank)[0]
	c.wing_commander = true
	return c


## A player based there, out flying.
func _player(who: String, rank: int, player_id := 77) -> Character:
	var ship := Build.starfury(galaxy, system, ef, Vector3(300.0 * player_id, 0, 5000))
	var c := ship.spawn_crew(Character.pilot_data(who, ef.faction_id, 1, galaxy.ids.next_pilot(), player_id, rank))
	if c.current_console == null:
		ShipLaunch.helm_console(ship).occupy(c)
	return _based(c)


## [param pilot], aboard the base, is out in a fighter at [param at] now.
func _put_out(pilot: Character, at: Vector3) -> Character:
	var data := pilot.serialize()
	pilot.free()
	var ship := Build.starfury(galaxy, system, ef, at)
	var c := ship.spawn_crew(data)
	if c.current_console == null:
		ShipLaunch.helm_console(ship).occupy(c)
	return c


func _threat() -> void:
	ef.contact_memory[999] = {"system": "Here"}


func _later(seconds: float) -> void:
	NetworkTime._tick += roundi(seconds * 60.0)


func _go_by(seconds: float) -> void:
	for i in roundi(seconds * 2.0):
		_later(0.5)
		wings.check(0.5)


func _wing() -> LedWing:
	return galaxy.state.led_wings.values()[0] if galaxy.state.led_wings else null


func _who(id: int) -> Character:
	return galaxy.zones.character_by_pilot_id(id)


## A cargo ship of the base's on its way to another station.
func _cargo_ship() -> Objective:
	var other := system.get_node_or_null("ships/Other") as Ship
	if other == null:
		other = Build.station(galaxy, system, "Other", ef, Vector3(0, 0, -60_000))
	var ship := Build.ship(galaxy, system, &"b5:ea_shuttle_cargo", ef, Vector3(0, 0, -6000 - 500 * galaxy.ids.next_ship()))
	return board.assign(Objective.Type.CARGO_RUN, 0, galaxy.ids.next_pilot(), ef.faction_id, {
		"anchor_ship_id": base.ship_id, "system": "Here", "from_id": base.ship_id, "to_id": other.ship_id,
		"good": &"b5:water", "units": 1, "step": CargoRun.Step.SELL, "craft_id": ship.ship_id,
		"craft_type": "b5:ea_shuttle_cargo", "sold": 0, "spent": 0, "earned": 0}, "Run")


func _missions(kind: String) -> Array[Objective]:
	return board.all().filter(func(o: Objective) -> bool: return WingMissions.is_kind(o, kind))


# Who takes one ------------------------------------------------------------------------

func test_a_wing_commander_takes_a_patrol_after_25_seconds() -> void:
	_threat()
	var calder := _commander()
	_pilots(5)
	var mission := WingMissions.offer_patrol(galaxy, base)
	_later(24.9)
	assert_false(missions.take_as_npc(calder), "left to the players")
	_later(0.2)
	assert_true(missions.take_as_npc(calder))
	assert_true(mission.is_led())
	assert_string_contains(mission.params.leader, calder.titled_name())
	assert_eq(mission.claims.size(), 0, "a mission's claims are its players'")
	var w := _wing()
	assert_eq(w.leader_pilot_id, calder.pilot_id)
	assert_eq(w.members.size(), 3)
	assert_does_not_have(w.members, calder.pilot_id)
	var order := wings.order_of(w)
	assert_eq(order.claims.size(), 4, "the leader holds the order, and is paid, as the others")
	assert_eq(order.params.places[3], calder.pilot_id)
	assert_eq(CrewOrders.held_claim(calder, galaxy), order, "and launches for it")


func test_the_take_orders_tree_takes_it() -> void:
	_threat()
	var calder := _commander()
	_pilots(2)
	WingMissions.offer_patrol(galaxy, base)
	_later(26)
	assert_eq(TreeRunner.of(load(TAKE), calder).tick(), BT.SUCCESS)
	assert_not_null(_wing())


func test_others_dont() -> void:
	_threat()
	var plain := _pilots(4, LIEUTENANT)
	WingMissions.offer_patrol(galaxy, base)
	_later(60)
	assert_false(missions.take_as_npc(plain[0]), "no wing commander")
	plain[0].wing_commander = true
	plain[0].rank = ENSIGN
	assert_false(missions.take_as_npc(plain[0]), "too low a rank")
	plain[0].rank = LIEUTENANT
	assert_true(missions.take_as_npc(plain[0]))


func test_only_while_hostiles_are_remembered() -> void:
	var calder := _commander()
	_pilots(3)
	WingMissions.offer_patrol(galaxy, base, 10, true)
	_cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	assert_eq(_missions(WingMissions.ESCORT).size(), 1)
	_later(60)
	assert_false(missions.take_as_npc(calder))
	_threat()
	assert_true(missions.take_as_npc(calder))


func test_a_cargo_ship_comes_before_a_patrol() -> void:
	_threat()
	var calder := _commander()
	_pilots(3)
	WingMissions.offer_patrol(galaxy, base)
	_cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	_later(26)
	assert_true(missions.take_as_npc(calder))
	assert_true(_missions(WingMissions.ESCORT)[0].is_led())
	assert_false(_missions(WingMissions.PATROL)[0].is_led())


func test_one_a_player_leads_is_left_alone() -> void:
	_threat()
	var calder := _commander()
	_pilots(3)
	var mission := WingMissions.offer_patrol(galaxy, base)
	assert_eq(missions.take(_player("Anna", LIEUTENANT), mission), "")
	_later(60)
	assert_false(missions.take_as_npc(calder))
	assert_eq(galaxy.state.led_wings.size(), 1)


func test_nobody_leads_alone_or_unpaid() -> void:
	_threat()
	var calder := _commander()
	WingMissions.offer_patrol(galaxy, base)
	_later(26)
	assert_false(missions.take_as_npc(calder), "one is no wing")
	_pilots(1)
	var treasury := galaxy.state.economy.treasury(ef)
	galaxy.state.economy.ledger.sink(treasury, treasury.balance - 199, "test")
	assert_false(missions.take_as_npc(calder), "two cost 200 cr")
	galaxy.state.economy.ledger.mint(treasury, 1, "test")
	assert_true(missions.take_as_npc(calder))


func test_the_patrol_keeps_its_pilots() -> void:
	_threat()
	var patrol := board.post(Objective.Type.PATROL, 0, ef.faction_id, 3,
			{"anchor_ship_id": base.ship_id, "system": "Here", "route": [Vector3(3000, 0, 0)]}, "Patrol")
	var calder := _commander()
	var others := _pilots(4)
	WingMissions.offer_patrol(galaxy, base)
	_later(26)
	assert_true(missions.take_as_npc(calder))
	assert_eq(_wing().members.size(), 1, "five free: three for the patrol, the leader and one more")
	assert_eq(others.filter(func(c: Character) -> bool: return board.claimed_by(c.pilot_id).is_empty()).size(), 3)
	assert_eq(patrol.open_slots(), 3)


func test_a_commander_on_patrol_leaves_it_if_somebody_can_take_the_place() -> void:
	_threat()
	var patrol := board.post(Objective.Type.PATROL, 0, ef.faction_id, 1,
			{"anchor_ship_id": base.ship_id, "system": "Here", "route": [Vector3(3000, 0, 0)]}, "Patrol")
	var calder := _put_out(_commander(), Vector3(0, 0, 8000))
	assert_eq(board.claim(patrol.id, calder.pilot_id, ef, galaxy.factions, base.ship_id), "")
	_pilots(1)
	WingMissions.offer_patrol(galaxy, base)
	_later(26)
	assert_false(missions.take_as_npc(calder), "the one free would have to fly the patrol")
	assert_has(patrol.claims, calder.pilot_id)
	_pilots(1)
	assert_true(missions.take_as_npc(calder))
	assert_eq(_wing().members.size(), 1)
	assert_eq(patrol.open_slots(), 1)
	assert_eq(CommanderReinforce.spare_pilots(board, base).size(), 0, "the last one is the patrol's")


func test_a_commander_with_other_orders_or_a_wreck_doesnt() -> void:
	_threat()
	_pilots(3)
	WingMissions.offer_patrol(galaxy, base)
	_later(26)
	var calder := _put_out(_commander(), Vector3(0, 0, 8000))
	var dock := board.assign(Objective.Type.DOCK, 0, calder.pilot_id, ef.faction_id,
			{"carrier_id": base.ship_id, "system": "Here"}, "Dock")
	assert_false(missions.take_as_npc(calder), "ordered home")
	board.cancel(dock.id)
	calder.current_ship.health = roundi(calder.current_ship.max_health * 0.4)
	assert_false(missions.take_as_npc(calder), "badly hit")
	calder.current_ship.health = calder.current_ship.max_health
	assert_true(missions.take_as_npc(calder))


# Players in it --------------------------------------------------------------------------

## Calder's patrol, all four out flying 9 km off the base.
func _led(kind := WingMissions.PATROL) -> Character:
	_threat()
	var calder := _commander()
	_pilots(3)
	if kind == WingMissions.ESCORT:
		_cargo_ship()
		WingMissions.keep_offered(galaxy, base)
	else:
		WingMissions.offer_patrol(galaxy, base)
	_later(26)
	assert_true(missions.take_as_npc(calder))
	var id := calder.pilot_id
	var i := 0
	for pilot_id: int in wings.order_of(_wing()).claims.duplicate():
		_put_out(_who(pilot_id), Vector3(400.0 * i, 0, 9000))
		i += 1
	_go_by(1.0)
	return _who(id)


func test_a_player_of_any_rank_joins_and_reads_its_orders() -> void:
	_led()
	var mission := _missions(WingMissions.PATROL)[0]
	var ben := _player("Ben", 0)
	assert_eq(missions.take(ben, mission), "")
	_go_by(1.0)
	assert_has(_wing().members, ben.pilot_id)
	assert_has(mission.claims, ben.pilot_id)
	assert_false(_who(_wing().leader_pilot_id).is_player(), "Calder still leads")


func test_a_player_lieutenant_who_joins_gets_the_lead() -> void:
	var calder := _led()
	var anna := _player("Anna", LIEUTENANT)
	assert_eq(missions.take(anna, _missions(WingMissions.PATROL)[0]), "")
	_go_by(1.0)
	assert_eq(_wing().leader_pilot_id, anna.pilot_id)
	assert_has(_wing().members, calder.pilot_id)
	assert_null(WingLeader.wing_of(calder, galaxy), "and Calder gives no orders")


func test_the_patrol_is_flown_to_its_end_and_paid() -> void:
	var before := galaxy.state.economy.treasury(ef).balance
	_led()
	var mission := _missions(WingMissions.PATROL)[0]
	_go_by(601.0)
	assert_eq(mission.state, Objective.State.COMPLETED)
	assert_eq(before - galaxy.state.economy.treasury(ef).balance, 800, "four pilots, ten minutes")


func test_a_leader_waiting_for_the_bay_isnt_lost() -> void:
	_threat()
	var calder := _commander()
	var id := calder.pilot_id
	_pilots(3)
	var mission := WingMissions.offer_patrol(galaxy, base)
	_later(26)
	missions.take_as_npc(calder)
	_go_by(200.0)
	assert_false(mission.is_closed())
	assert_eq(_wing().leader_pilot_id, calder.pilot_id)
	var first := _put_out(_who(_wing().members[0]), Vector3(0, 0, 9000))
	_go_by(1.0)
	assert_eq(_wing().leader_pilot_id, first.pilot_id, "but somebody out leads meanwhile")
	_put_out(_who(id), Vector3(500, 0, 9000))
	_go_by(1.0)
	assert_eq(_wing().leader_pilot_id, id)


# Its orders -----------------------------------------------------------------------------

## [param leader] looks round, its side seeing every Raider there is, and gives orders.
func _think(leader: Character) -> void:
	_see(leader)
	if _brain == null:
		_brain = TreeRunner.of(load(LEAD), leader)
	_brain.tick()


func _see(leader: Character) -> void:
	leader.current_ship.detected_ships.clear()
	for ship in system.get_ships():
		if ship.faction == raiders and not ship.is_queued_for_deletion():
			leader.current_ship.detected_ships.append(ship)


func _raider(at: Vector3) -> Ship:
	var ship := Build.starfury(galaxy, system, raiders, at)
	ship.spawn_crew(Character.pilot_data("Raider", raiders.faction_id, 1, galaxy.ids.next_pilot()))
	return ship


func _told(id := 0) -> LedWings.Order:
	return _wing().order_of(id)


func test_a_patrol_forms_up_on_the_way() -> void:
	var calder := _led()
	assert_eq(_told(), LedWings.Order.ENGAGE_AT_WILL, "until its leader has looked round")
	_think(calder)
	assert_eq(_told(), LedWings.Order.FORM_UP)


func test_it_attacks_one_hostile_and_engages_several_at_will() -> void:
	var calder := _led()
	_think(calder)
	var first := _raider(Vector3(0, 0, 12_000))
	_think(calder)
	assert_eq(_told(), LedWings.Order.ATTACK)
	assert_eq(_wing().given_to(0).target_id, first.ship_id)
	assert_eq(Engagement.nearest_hostile(calder), first, "the leader obeys it too")
	var second := _raider(Vector3(2000, 0, 12_000))
	_think(calder)
	assert_eq(_told(), LedWings.Order.ENGAGE_AT_WILL)
	first.free()
	_think(calder)
	assert_eq(_told(), LedWings.Order.ENGAGE_AT_WILL, "one left: nobody needs telling again")
	second.free()
	_later(WingLeader.LOST_FOR + 0.5)
	_think(calder)
	assert_eq(_told(), LedWings.Order.FORM_UP)


func test_a_contact_lost_for_a_moment_changes_no_orders() -> void:
	var calder := _led()
	_think(calder)
	var foe := _raider(Vector3(0, 0, 12_000))
	_think(calder)
	var given := _wing().given_to(0)
	assert_eq(given.kind, LedWings.Order.ATTACK)
	foe.place(Transform3D(Basis(), Vector3(0, 0, 15_000)))  # 6 km: near only to those after it already.
	calder.current_ship.detected_ships.clear()
	_later(1.0)
	_brain.tick()
	assert_same(_wing().given_to(0), given)
	_think(calder)
	assert_same(_wing().given_to(0), given)
	calder.current_ship.detected_ships.clear()
	_later(WingLeader.LOST_FOR + 0.5)
	_brain.tick()
	assert_eq(_told(), LedWings.Order.FORM_UP, "gone for good")


func test_a_hostile_near_any_of_them_counts_but_not_a_far_one() -> void:
	var calder := _led()
	_think(calder)
	_raider(Vector3(0, 0, 15_000))
	_think(calder)
	assert_eq(_told(), LedWings.Order.FORM_UP, "6 km off: beyond the doctrine's 5")
	_who(_wing().members[0]).current_ship.place(Transform3D(Basis(), Vector3(0, 0, 11_000)))
	_think(calder)
	assert_eq(_told(), LedWings.Order.ATTACK)
	_who(_wing().members[0]).current_ship.place(Transform3D(Basis(), Vector3(400, 0, 9000)))
	_think(calder)
	assert_eq(_told(), LedWings.Order.ATTACK, "they are after it: 7.5 km")


func test_it_isnt_led_away_from_the_base() -> void:
	var calder := _led()
	for id: int in [calder.pilot_id] + _wing().members:
		_who(id).current_ship.place(Transform3D(Basis(), Vector3(id * 300.0, 0, 48_000)))
	_raider(Vector3(0, 0, 51_000))
	_think(calder)
	assert_eq(_told(), LedWings.Order.FORM_UP)


## A neutral side's ship, 2 km off the wing and seen by all of it.
func _neutral() -> Ship:
	var side := _faction("Strangers")
	var ship := Build.starfury(galaxy, system, side, Vector3(400, 0, 11_000))
	ship.spawn_crew(Character.pilot_data("Stranger", side.faction_id, 1, galaxy.ids.next_pilot()))
	for id: int in [_wing().leader_pilot_id] + _wing().members:
		_who(id).current_ship.detected_ships.append(ship)
	return ship


func test_a_wingman_shot_by_a_neutral_may_fight_back() -> void:
	var calder := _led()
	_think(calder)
	var stranger := _neutral()
	_brain.tick()
	assert_eq(_told(), LedWings.Order.FORM_UP, "it has done nothing")
	var mate := _who(_wing().members[0])
	mate.current_ship.damage_log.hit_by(stranger.ship_id)
	_brain.tick()
	assert_eq(_told(), LedWings.Order.ENGAGE_AT_WILL, "the leader wasn't hit, so it can't order an attack on it")
	assert_eq(Engagement.nearest_hostile(mate), stranger)
	var given := _wing().given_to(0)
	_brain.tick()
	assert_same(_wing().given_to(0), given, "told once")


func test_a_neutral_that_shot_the_leader_is_attacked_by_all() -> void:
	var calder := _led()
	_think(calder)
	var stranger := _neutral()
	calder.current_ship.damage_log.hit_by(stranger.ship_id)
	_brain.tick()
	assert_eq(_told(), LedWings.Order.ATTACK)
	assert_eq(Engagement.nearest_hostile(_who(_wing().members[0])), stranger)


func test_half_the_wing_lost_goes_home() -> void:
	var calder := _led()
	var mission := _missions(WingMissions.PATROL)[0]
	var mates := _wing().members.duplicate()
	_who(mates[0]).current_ship.health = 0
	_go_by(1.0)
	_think(calder)
	assert_not_null(_wing(), "three of four are left")
	_who(mates[1]).current_ship.health = 0
	_go_by(1.0)
	_think(calder)
	assert_null(_wing())
	assert_eq(mission.state, Objective.State.CANCELLED)
	assert_eq(CrewOrders.held_claim(calder, galaxy), null)
	assert_true(board.assigned_to(calder.pilot_id).any(
			func(o: Objective) -> bool: return o.type == Objective.Type.DOCK), "ordered home")


func test_a_player_with_them_makes_up_for_one_lost() -> void:
	var calder := _led()
	missions.take(_player("Ben", ENSIGN), _missions(WingMissions.PATROL)[0])
	for id: int in _wing().members.slice(0, 2):
		_who(id).current_ship.health = 0
	_go_by(1.0)
	_think(calder)
	assert_not_null(_wing())


## Anna's patrol with three pilots, two of whom she sends home before she is shot down: an NPC leads the last.
func test_pilots_a_player_sent_home_arent_lost() -> void:
	_pilots(3)
	var anna := _player("Anna", LIEUTENANT)
	assert_eq(missions.take(anna, WingMissions.offer_patrol(galaxy, base)), "")
	for id: int in _wing().members.duplicate():
		_put_out(_who(id), Vector3(400.0 * id, 0, 9000))
	_go_by(1.0)
	for id: int in _wing().members.slice(0, 2):
		wings.give_order(anna, LedWings.Order.RETURN_TO_BASE, id)
	anna.current_ship.health = 0
	_go_by(1.0)
	var last := _who(_wing().leader_pilot_id)
	assert_false(last.is_player())
	_think(last)
	assert_not_null(_wing(), "nobody of those who stayed is lost")


func test_pilots_lost_after_others_were_sent_home_count() -> void:
	_pilots(3)
	var anna := _player("Anna", LIEUTENANT)
	assert_eq(missions.take(anna, WingMissions.offer_patrol(galaxy, base)), "")
	for id: int in _wing().members.duplicate():
		_put_out(_who(id), Vector3(400.0 * id, 0, 9000))
	_go_by(1.0)
	var mates := _wing().members.duplicate()
	wings.give_order(anna, LedWings.Order.RETURN_TO_BASE, mates[0])
	assert_false(WingLeader.half_is_lost(galaxy, _wing()))
	anna.current_ship.health = 0
	_who(mates[1]).current_ship.health = 0
	_go_by(1.0)
	assert_true(WingLeader.half_is_lost(galaxy, _wing()), "one of the two who stayed")


func _hurt(id: int, part: float) -> Ship:
	var ship := _who(id).current_ship
	ship.health = roundi(ship.max_health * part)
	return ship


func test_a_badly_hit_wingman_is_covered_while_hostiles_are_near() -> void:
	var calder := _led()
	var hurt := _hurt(_wing().members[0], 0.4)
	_think(calder)
	assert_eq(_wing().orders.size(), 1, "nothing to be covered from")
	var foe := _raider(Vector3(0, 0, 12_000))
	_raider(Vector3(1000, 0, 12_000))
	_think(calder)
	var covering := _wing().orders.keys().filter(func(id: int) -> bool: return id != 0)
	assert_eq(covering, [_wing().members[1]], "the nearest who is sound")
	assert_eq(_told(covering[0]), LedWings.Order.COVER)
	assert_eq(_wing().given_to(covering[0]).target_id, hurt.ship_id)
	_think(calder)
	assert_eq(_wing().orders.size(), 2, "one is enough")
	hurt.health = hurt.max_health
	_think(calder)
	assert_eq(_wing().orders.keys(), [0], "back with the rest")
	assert_not_null(foe)


func test_a_badly_hit_leader_is_covered_on_a_patrol() -> void:
	var calder := _led()
	_hurt(calder.pilot_id, 0.4)
	_raider(Vector3(0, 0, 12_000))
	_think(calder)
	var covering := _wing().orders.keys().filter(func(id: int) -> bool: return id != 0)
	assert_eq(covering.size(), 1)
	assert_eq(_told(covering[0]), LedWings.Order.COVER)
	var given := _wing().given_to(covering[0])
	_who(covering[0]).current_ship.place(Transform3D(Basis(), Vector3(3000, 0, 9000)))
	_think(calder)
	assert_eq(_wing().orders.keys().size(), 2, "and no second one, though another is nearer now")
	assert_same(_wing().given_to(covering[0]), given, "nor told again")
	_hurt(calder.pilot_id, 1.0)
	_think(calder)
	assert_eq(_wing().orders.keys(), [0], "back with the rest")


func test_a_badly_hit_leader_of_an_escort_draws_nobody_off() -> void:
	var calder := _led(WingMissions.ESCORT)
	_hurt(calder.pilot_id, 0.4)
	_raider(Vector3(0, 0, 12_000))
	_think(calder)
	assert_eq(_wing().orders.keys(), [0], "all of them keep beside the cargo ship")


func test_an_escort_covers_the_cargo_ship_throughout() -> void:
	var calder := _led(WingMissions.ESCORT)
	_think(calder)
	assert_eq(_told(), LedWings.Order.COVER)
	var ship_id := int(_missions(WingMissions.ESCORT)[0].params.charge_id)
	assert_eq(EscortDuty.beside(galaxy, ship_id), wings.order_of(_wing()))
	assert_null(EscortDuty.order_for(galaxy, ship_id))
	_raider(Vector3(0, 0, 12_000))
	_think(calder)
	assert_eq(_told(), LedWings.Order.COVER, "not drawn off")
	assert_true(EscortDuty.is_missing_escorts(galaxy, EscortDuty.ship_anywhere(galaxy, ship_id)), "it waits for them")


func test_an_order_is_given_once() -> void:
	var calder := _led()
	_raider(Vector3(0, 0, 12_000))
	_think(calder)
	var given := _wing().given_to(0)
	_think(calder)
	assert_same(_wing().given_to(0), given)


func test_a_player_who_leads_gets_no_orders_given_for_them() -> void:
	_pilots(3)
	var anna := _player("Anna", LIEUTENANT)
	missions.take(anna, WingMissions.offer_patrol(galaxy, base))
	assert_null(WingLeader.wing_of(anna, galaxy))


func test_the_fight_tree_runs_it_first() -> void:
	var root: BTTask = (load("res://ai/trees/fight.tres") as BehaviorTree).root_task
	assert_eq((root.get_child(0).get_child(0) as BTSubtree).subtree.resource_path, LEAD)
	assert_is(root.get_child(0), BTAlwaysFail, "or its leader would never fight")
	var calder := _led()
	FightTree.think(calder)
	assert_eq(_told(), LedWings.Order.FORM_UP)


# Instead of ordinary escorts ------------------------------------------------------------

func _remember() -> void:
	ef.system_threats.get_or_add("Here", {})[900] = {"seen": 0.0, "local": Vector3.ZERO}


func test_a_wing_goes_instead_of_the_pair() -> void:
	_remember()
	var calder := _commander()
	_pilots(5)
	var run := _cargo_ship()
	assert_eq(CommanderEscort.send(galaxy, base).size(), 0)
	assert_eq(_missions(WingMissions.ESCORT).size(), 1, "offered at once")
	_later(26)
	assert_eq(CommanderEscort.send(galaxy, base).size(), 0, "still waiting for it")
	assert_true(missions.take_as_npc(calder))
	assert_eq(CommanderEscort.send(galaxy, base).size(), 0, "it has its wing")
	assert_false(run.params.get("escorted", false))


func test_without_a_commander_who_can_the_pair_goes_at_once() -> void:
	_remember()
	_pilots(4)
	_cargo_ship()
	assert_eq(CommanderEscort.send(galaxy, base).size(), 1)


func test_while_the_commander_fights_the_pair_goes_at_once() -> void:
	_remember()
	var calder := _put_out(_commander(), Vector3(0, 0, 9000))
	_pilots(5)
	_cargo_ship()
	calder.ai_pilot.engage(_raider(Vector3(0, 0, 12_000)))
	assert_eq(CommanderEscort.send(galaxy, base).size(), 1, "it takes nothing before its fight is over")


func test_without_the_money_the_pair_goes_at_once() -> void:
	_remember()
	_commander()
	_pilots(4)
	_cargo_ship()
	var treasury := galaxy.state.economy.treasury(ef)
	galaxy.state.economy.ledger.sink(treasury, treasury.balance, "test")
	assert_eq(CommanderEscort.send(galaxy, base).size(), 1)


func test_a_second_cargo_ship_gets_the_pair() -> void:
	_remember()
	_commander()
	_pilots(7)
	_cargo_ship()
	_cargo_ship()
	assert_eq(CommanderEscort.send(galaxy, base).size(), 1, "one offer at a time")


func test_once_its_wing_is_called_off_the_pair_goes() -> void:
	_remember()
	var calder := _led(WingMissions.ESCORT)
	_pilots(3)
	wings.give_order(calder, LedWings.Order.RETURN_TO_BASE)
	assert_eq(CommanderEscort.send(galaxy, base).size(), 1)


func test_a_wing_doesnt_join_the_pair() -> void:
	_remember()
	_pilots(2)
	WingMissions.offer_escort(galaxy, base, _cargo_ship())
	assert_eq(CommanderEscort.send(galaxy, base).size(), 1)
	var calder := _commander()
	_pilots(3)
	_later(26)
	assert_false(missions.take_as_npc(calder))


## The pair went, then a player took the offer, and an NPC leads after her: both keep beside the cargo ship.
func test_a_wing_keeps_out_of_the_pairs_places() -> void:
	_remember()
	_pilots(6)
	var run := _cargo_ship()
	WingMissions.keep_offered(galaxy, base)
	var pair := CommanderEscort.send(galaxy, base)[0]
	var anna := _player("Anna", LIEUTENANT)
	assert_eq(missions.take(anna, _missions(WingMissions.ESCORT)[0]), "")
	for id: int in _wing().members + pair.claims:
		_put_out(_who(id), Vector3(400.0 * id, 0, 9000))
	_go_by(1.0)
	anna.current_ship.health = 0
	_go_by(1.0)
	var order := wings.order_of(_wing())
	assert_eq(int(order.params.charge_id), int(run.params.craft_id))
	var taken := {}
	for id: int in order.claims + pair.claims:
		var pilot := _who(id)
		TreeRunner.of(_keep_formation(), pilot).tick()
		assert_eq(pilot.ai_pilot.escorting().ship_id, int(run.params.craft_id))
		assert_false(taken.has(pilot.ai_pilot.escort_place()), "place %d is taken" % pilot.ai_pilot.escort_place())
		taken[pilot.ai_pilot.escort_place()] = true
	assert_eq(taken.size(), 5)


func _keep_formation() -> BehaviorTree:
	var tree := BehaviorTree.new()
	tree.root_task = (load("res://ai/tasks/escort/keep_formation.gd") as GDScript).new()
	return tree


func test_the_panel_counts_the_npcs_flying_too() -> void:
	_led()
	var ben := _player("Ben", 0)
	var mission := _missions(WingMissions.PATROL)[0]
	assert_string_contains(_panel_text(ben), "(4 flying)")
	missions.take(ben, mission)
	_go_by(0.5)
	assert_string_contains(_panel_text(ben), "(5 flying)")
	_who(_wing().members[0]).current_ship.health = 0
	_go_by(0.5)
	assert_string_contains(_panel_text(ben), "(4 flying)")


func _panel_text(who: Character) -> String:
	var panel := ObjectivesPanel.new()
	add_child_autofree(panel)
	panel.refresh(board, who, galaxy.factions)
	return " ".join(panel.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
