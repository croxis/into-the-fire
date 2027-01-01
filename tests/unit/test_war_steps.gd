extends GutTest
## One shared score per pair of factions, and war in steps (story events 2, #121; owner,
## 2026-12-30): from -10 a side attacks the other's ships in systems it controls, from -20
## both also on a tachyon beam between a system of each, from -30 everywhere. A ship that is
## hit may always fight back, and stations refuse exactly whom they would attack.

const EARTH := Vector3(0, 0, 0)
const NARN_HOME := Vector3(200000, 0, 0)
const NEUTRAL := Vector3(0, 0, -200000)

var galaxy: Galaxy
var ea: Faction
var b5: Faction
var narn: Faction
var sol: System
var homeworld: System
var ran: System
var hyperspace: System


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.state.world_seed = 1234
	ea = galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	narn = galaxy.factions.create("Narn Regime")
	sol = _system("Sol", EARTH, ea)
	homeworld = _system("Narn", NARN_HOME, narn)
	ran = _system("Ran", NEUTRAL, null)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)


func _system(title: String, point: Vector3, owner_side: Faction) -> System:
	var s: System = preload("res://systems/system_template.tscn").instantiate()
	s.name = title
	s.hyperspace_point = point
	s.claimed_by_id = owner_side.faction_id if owner_side else FactionRegistry.NO_FACTION
	galaxy.zones.add_system(s)
	var g: SpaceObject = Content.instantiate(&"b5:jump_gate")
	g.ship_id = galaxy.ids.next_ship()
	g.name = "Gate"
	s.add_object(g)
	return s


func _ship(side: Faction, where: System, at := Vector3.ZERO, id := &"b5:aurora_starfury") -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	where.add_ship(ship)
	ship.faction_id = side.faction_id
	ship.place(Transform3D(Basis(), at))
	return ship


func _pilot(ship: Ship) -> Character:
	return ship.spawn_crew(Character.pilot_data("P", ship.faction_id, 0, galaxy.ids.next_pilot()))


func _score(score: int) -> void:
	galaxy.factions.set_score(ea, narn, score)


## Who attacks whom beside a ship at [param at] in [param where]: "" nobody, "ea", "narn" or "both".
func _who_attacks(where: System, at := Vector3(0, 0, 5000)) -> String:
	var here := _ship(b5, where, at)
	var ours := Hostility.attacks(b5, narn, here)
	var theirs := Hostility.attacks(narn, b5, here)
	here.free()
	return "both" if ours and theirs else "ea" if ours else "narn" if theirs else ""


# One score -------------------------------------------------------------------

func test_a_pair_shares_one_score_whoever_is_named_first() -> void:
	galaxy.factions.set_score(narn, ea, -12)
	assert_eq(Hostility.score(ea, narn), -12)
	assert_eq(Hostility.score(narn, ea), -12)
	galaxy.factions.set_score(ea, narn, 4)
	assert_eq(Hostility.score(narn, ea), 4, "one number, not two")


func test_factions_below_share_it_but_for_a_score_of_their_own() -> void:
	_score(-30)
	assert_eq(Hostility.score(b5, narn), -30)
	assert_eq(Hostility.score(narn, b5), -30)
	galaxy.factions.set_score(narn, b5, 5)
	assert_eq(Hostility.score(b5, narn), 5)
	assert_eq(Hostility.score(ea, narn), -30)


func test_no_score_is_neutral_and_none_is_kept_with_oneself() -> void:
	assert_eq(Hostility.score(ea, narn), 0)
	galaxy.factions.set_score(ea, ea, -30)
	assert_eq(Hostility.score(ea, ea), 0)
	assert_eq(Hostility.score(ea, null), 0)


func test_clients_get_the_same_scores() -> void:
	_score(-17)
	var copy := FactionRegistry.from_data(galaxy.factions.to_data())
	assert_eq(Hostility.score(copy.get_by_id(b5.faction_id), copy.get_by_id(narn.faction_id)), -17)


func test_two_old_one_way_standings_become_the_worse_one() -> void:
	var data := galaxy.factions.to_data()
	for entry: Dictionary in data.factions:
		if entry.id == ea.faction_id:
			entry.relations = {narn.faction_id: 3}
		elif entry.id == narn.faction_id:
			entry.relations = {ea.faction_id: -8}
	var copy := FactionRegistry.from_data(data)
	assert_eq(copy.own_score(ea.faction_id, narn.faction_id), -8)


# The steps, by place ----------------------------------------------------------

func test_down_to_minus_9_nobody_attacks_anywhere() -> void:
	_score(-9)
	for where: System in [sol, homeworld, ran]:
		assert_eq(_who_attacks(where), "", String(where.name))
	assert_eq(_who_attacks(hyperspace, NARN_HOME / 2), "")


func test_from_minus_10_a_side_attacks_in_systems_it_controls_only() -> void:
	for score in [-10, -19]:
		_score(score)
		assert_eq(_who_attacks(sol), "ea")
		assert_eq(_who_attacks(homeworld), "narn")
		assert_eq(_who_attacks(ran), "", "claimed by nobody")
		assert_eq(_who_attacks(hyperspace, NARN_HOME / 2), "", "hyperspace is neutral")


func test_from_minus_20_also_on_a_beam_between_a_system_of_each() -> void:
	for score in [-20, -29]:
		_score(score)
		assert_eq(_who_attacks(hyperspace, NARN_HOME / 2), "both")
		assert_eq(_who_attacks(hyperspace, NARN_HOME / 2 + Vector3(0, 10000, 0)), "", "off the beam")
		assert_eq(_who_attacks(hyperspace, NEUTRAL / 2), "", "the beam to Ran is no border")
		assert_eq(_who_attacks(sol), "ea")
		assert_eq(_who_attacks(ran), "")


func test_a_border_moves_with_the_system() -> void:
	_score(-20)
	ran.claimed_by_id = narn.faction_id
	assert_eq(_who_attacks(hyperspace, NEUTRAL / 2), "both")


func test_from_minus_30_it_is_war_everywhere() -> void:
	for score in [-30, -45]:
		_score(score)
		for where: System in [sol, homeworld, ran]:
			assert_eq(_who_attacks(where), "both", String(where.name))
		assert_eq(_who_attacks(hyperspace, NEUTRAL / 2 + Vector3(0, 50000, 0)), "both")


func test_a_third_partys_system_is_neutral() -> void:
	var centauri := galaxy.factions.create("Centauri")
	ran.claimed_by_id = centauri.faction_id
	_score(-10)
	assert_eq(_who_attacks(ran), "")


# Who does what about it --------------------------------------------------------

func test_a_ship_that_is_hit_may_fight_back() -> void:
	var mine := _ship(b5, ran)
	var me := _pilot(mine)
	var theirs := _ship(narn, ran, Vector3(0, 0, -1000))
	assert_false(Hostility.hostile_to(me, theirs, false), "neutral")
	_hit(mine, theirs)
	assert_true(Hostility.hostile_to(me, theirs, false), "it shot first")
	assert_false(Hostility.hostile_to(_pilot(_ship(b5, ran)), theirs, false), "not everybody else")
	assert_false(Hostility.hostile_to(_pilot(theirs), mine, false), "nor the one who shot")


## A client hears who hit its ship from the server (Guns.announce_attacker), so its HUD and wing menu say
## what the server will.
func test_a_client_told_who_hit_its_ship_sees_them_as_hostile() -> void:
	var mine := _ship(b5, ran)
	var me := _pilot(mine)
	var theirs := _ship(narn, ran, Vector3(0, 0, -1000))
	assert_eq(ContactBrackets.side_of(theirs, b5, false, me), ContactBrackets.Side.OTHER)
	var client := SceneMultiplayer.new()
	var peer := ENetMultiplayerPeer.new()
	peer.create_client("127.0.0.1", 9)  # Never connects: a client all the same.
	client.multiplayer_peer = peer
	get_tree().set_multiplayer(client, mine.get_path())
	mine.guns._hit_by(theirs.ship_id)
	get_tree().set_multiplayer(null, mine.get_path())
	peer.close()
	assert_eq(ContactBrackets.side_of(theirs, b5, false, me), ContactBrackets.Side.HOSTILE)


## Told once a second however fast they fire, and only of a ship that client has (fog of war).
func test_whom_the_server_tells_who_hit_a_ship() -> void:
	var saved := NetworkTime._tick
	var mine := _ship(b5, ran)
	var theirs := _ship(narn, ran, Vector3(0, 0, -1000))
	var player := mine.spawn_crew(Character.pilot_data("Anna", b5.faction_id, 5, galaxy.ids.next_pilot(), 7, 0))
	_pilot(mine)  # An NPC aboard: nobody to tell.
	assert_eq(mine.guns.players_to_tell(theirs), [] as Array[Character], "never seen by them")
	galaxy.interest._known[5] = {theirs: true}
	assert_eq(mine.guns.players_to_tell(theirs), [player] as Array[Character])
	assert_eq(mine.guns.players_to_tell(null), [] as Array[Character], "gone since it fired")
	assert_true(mine.guns.is_news(theirs.ship_id))
	assert_false(mine.guns.is_news(theirs.ship_id), "the next bolt")
	NetworkTime._tick += Guns.TELL_TICKS
	assert_true(mine.guns.is_news(theirs.ship_id))
	NetworkTime._tick = saved


## The whole way, over a real connection: a shot hits on the server, and the other machine's copy of the
## ship knows who fired it.
func test_a_hit_on_the_server_reaches_the_players_client() -> void:
	var ends: Array[ENetMultiplayerPeer] = [ENetMultiplayerPeer.new(), ENetMultiplayerPeer.new()]
	assert_eq(ends[0].create_server(2297), OK)
	ends[1].create_client("127.0.0.1", 2297)
	var mine := _ship(b5, ran)
	var theirs := _ship(narn, ran, Vector3(0, 0, -1000))
	# The client's copy: in a place of its own, out of this world.
	var copy: Ship = Content.instantiate(&"b5:aurora_starfury")
	add_child_autofree(copy)
	var ships: Array[Ship] = [mine, copy]
	var apis: Array[SceneMultiplayer] = [SceneMultiplayer.new(), SceneMultiplayer.new()]
	for i in 2:
		apis[i].multiplayer_peer = ends[i]
		get_tree().set_multiplayer(apis[i], ships[i].get_path())
	var give_up := Time.get_ticks_msec() + 5000
	while apis[0].get_peers().is_empty() and Time.get_ticks_msec() < give_up:
		await get_tree().process_frame
	var peer := ends[1].get_unique_id()
	assert_has(apis[0].get_peers(), peer, "connected")
	mine.spawn_crew(Character.pilot_data("Anna", b5.faction_id, peer, galaxy.ids.next_pilot(), 7, 0))
	galaxy.interest._known[peer] = {mine: true, theirs: true}
	_hit(mine, theirs)
	while not copy.damage_log.was_hit_by(theirs.ship_id) and Time.get_ticks_msec() < give_up:
		await get_tree().process_frame
	assert_true(copy.damage_log.was_hit_by(theirs.ship_id))
	for i in 2:
		get_tree().set_multiplayer(null, ships[i].get_path())
		ends[i].close()


func test_it_forgets_an_attack_after_a_while() -> void:
	var saved := NetworkTime._tick
	var mine := _ship(b5, ran)
	var theirs := _ship(narn, ran, Vector3(0, 0, -1000))
	_hit(mine, theirs)
	NetworkTime._tick += DamageLog.FIGHTS_BACK_TICKS + 1
	assert_false(Hostility.hostile_to(_pilot(mine), theirs, false))
	NetworkTime._tick = saved


func test_a_stray_shot_of_its_own_side_starts_no_fight() -> void:
	var mine := _ship(b5, ran)
	var friend := _ship(ea, ran, Vector3(0, 0, -1000))
	_hit(mine, friend)
	assert_false(Hostility.hostile_to(_pilot(mine), friend, false))


func _hit(target: Ship, by: Ship) -> void:
	var shot := Shot.new(Vector3.ZERO, Vector3.FORWARD, 0, 1.0, by)
	shot.side = by.faction
	target.take_shot(1.0, shot)


func test_the_hud_warns_of_who_would_attack_me_too() -> void:
	_score(-10)
	var me := _pilot(_ship(b5, homeworld))
	var guard := _ship(narn, homeworld, Vector3(0, 0, -1000))
	assert_false(Hostility.hostile_to(me, guard, false), "I start nothing in their system")
	assert_eq(ContactBrackets.side_of(guard, b5, false, me), ContactBrackets.Side.HOSTILE)
	assert_eq(ContactBrackets.side_of(guard, b5), ContactBrackets.Side.HOSTILE)


func test_a_cargo_ship_fears_those_who_would_attack_it_there() -> void:
	_score(-10)
	for case: Array in [[homeworld, true], [sol, false], [ran, false]]:
		var mine := _ship(b5, case[0])
		var other := _ship(narn, case[0], Vector3(0, 0, -1000))
		assert_eq(Hostility.threatens(other, _pilot(mine), false), case[1], String(case[0].name))


func test_a_station_refuses_whom_its_side_would_attack_there() -> void:
	# Babylon 5, in Ran, which nobody claims, stays open until full war.
	for case: Array in [[-10, sol, true], [-10, ran, false], [-29, ran, false], [-30, ran, true], [-9, sol, false]]:
		_score(case[0])
		var station := _ship(b5, case[1], Vector3(0, 0, 9000), &"b5:babylon_5")
		var visitor := _ship(narn, case[1])
		assert_eq(DockingPolicy.side_refusal(station, visitor) != "", case[2], "docking %s" % [case])
		var market := station.get_component(Market) as Market
		if market:
			assert_eq(market.serves(_pilot(visitor)), not case[2], "trade %s" % [case])
		station.free()
		visitor.free()


func test_a_commander_counts_only_whom_its_side_attacks_there() -> void:
	_score(-10)
	for case: Array in [[sol, 1], [ran, 0]]:
		var station := _ship(b5, case[0], Vector3(0, 0, 9000), &"b5:hyperion")
		station.detected_ships.append(_ship(narn, case[0]))
		b5.contact_memory.clear()
		ThreatAssessment.observe(station, 0.0)
		assert_eq(b5.contact_memory.size(), case[1], String(case[0].name))
		station.free()  # Or what it saw would count for the next.


# Clients: they know who claims a system and which sides share a border -----------------

func test_clients_learn_claims_and_borders() -> void:
	_score(-20)
	var rules: Dictionary = WorldReplicator.snapshot_of(galaxy.factions, galaxy.zones).system_rules
	assert_eq(rules["Sol"].claimed_by, ea.faction_id)
	assert_false(rules.has("Ran"), "nothing to say of it")
	assert_eq(rules[String(hyperspace.name)].borders, [Vector2i(ea.faction_id, narn.faction_id)])


func test_a_client_without_beams_warns_all_over_hyperspace() -> void:
	# Beams are the server's alone (fog of war), so its HUD marks a little too much, never too little.
	_score(-20)
	hyperspace.borders = Borders.pairs(hyperspace)
	hyperspace.beams = TachyonBeams.new()
	assert_eq(_who_attacks(hyperspace, NARN_HOME / 2), "both")


# Patrols ------------------------------------------------------------------------

func test_patrols_fly_the_whole_beam_of_a_disputed_border() -> void:
	var far := func(side: Faction) -> Array:
		var outs := HyperspacePatrol.circuit(galaxy, "Sol", side).map(
				func(p: Vector3) -> float: return snappedf(p.distance_to(EARTH), 1.0))
		outs.sort()
		return outs.slice(-2)
	_score(-19)
	assert_eq(far.call(b5), [50000.0, 50000.0], "as ever")
	_score(-20)
	assert_eq(far.call(b5), [50000.0, 185000.0], "to Narn: 10 km + 5 km short of its beacon; not to Ran")


# Locked pairs --------------------------------------------------------------------

func test_a_lock_covers_the_factions_below() -> void:
	galaxy.factions.lock(narn, ea)
	assert_true(galaxy.factions.is_locked(ea, narn))
	assert_true(galaxy.factions.is_locked(b5, narn))
	assert_false(galaxy.factions.is_locked(ea, b5))


func test_the_sandbox_raiders_are_locked_at_war() -> void:
	for id: StringName in [&"b5:sandbox", &"b5:pve", &"b5:testbox"]:
		var scenario := load(Content.path_of(id)) as Scenario
		assert_eq(ScenarioLoader.validate(scenario, Content.registry), PackedStringArray())
		var sides := ScenarioLoader.build_factions(scenario)
		var raiders := sides.find_by_name("Raiders")
		for other: String in ["Earth Alliance", "Centauri", "Narn", "Minbari"]:
			var enemy := sides.find_by_name(other)
			if enemy == null:
				continue  # Not in PvE.
			assert_true(Hostility.at_war(raiders, enemy), "%s in %s" % [other, id])
			assert_true(sides.is_locked(raiders, enemy), "%s in %s" % [other, id])


func test_an_old_sandbox_save_goes_to_war_everywhere() -> void:
	var saved := WorldSave.Saved.new()
	saved.scenario_id = &"b5:sandbox"
	saved.factions = FactionRegistry.new()
	var alliance := saved.factions.create("Earth Alliance")
	var raiders := saved.factions.create("Raiders")
	saved.factions.set_score(raiders, alliance, -10)
	var migration: ContentMigration = load("res://content/migrations/raiders_at_war.gd").new()
	assert_has(migration.scenarios, &"b5:sandbox")
	assert_has(migration.scenarios, &"b5:testbox")
	migration.migrate(saved)
	assert_eq(Hostility.score(raiders, alliance), -30)
	saved.factions.set_score(raiders, alliance, -50)
	migration.migrate(saved)
	assert_eq(Hostility.score(raiders, alliance), -50, "never better than it was")
