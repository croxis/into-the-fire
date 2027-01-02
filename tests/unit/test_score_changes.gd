extends GutTest
## A pair's score changed during play (story events 3, #122): FactionScores.change_to, what it
## refuses and announces, what clients learn of it, what it does to fights, docking and orders
## already under way, in both directions, and the host's command. Steps of war: test_war_steps.gd.

const Ticks := preload("res://tests/unit/ticks.gd")
const PORT := 2297

var galaxy: Galaxy
var ea: Faction
var b5: Faction
var narn: Faction
var raiders: Faction
var sol: System
var ran: System
var _heard: Array[Array] = []
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	NetworkTime._tick = 1000
	_heard.clear()
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.active_galaxy = true  # A world, as far as commands go; nothing built.
	ea = galaxy.factions.create("Earth Alliance", true)
	b5 = galaxy.factions.create("Babylon 5", true, false, ea)
	narn = galaxy.factions.create("Narn Regime", true)
	raiders = galaxy.factions.create("Raiders", true)
	sol = _system("Sol", ea)
	ran = _system("Ran", null)
	galaxy.happenings.standing_changed.connect(func(a: int, b: int, before: int, now: int) -> void:
			_heard.append([a, b, before, now]))


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _system(title: String, owner_side: Faction) -> System:
	var s: System = preload("res://systems/system_template.tscn").instantiate()
	s.name = title
	s.claimed_by_id = owner_side.faction_id if owner_side else FactionRegistry.NO_FACTION
	galaxy.zones.add_system(s)
	return s


func _ship(side: Faction, where: System, at := Vector3.ZERO, id := &"b5:aurora_starfury") -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	where.add_ship(ship)
	ship.faction_id = side.faction_id
	ship.place(Transform3D(Basis(), at))
	return ship


func _pilot(ship: Ship, peer := 0) -> Character:
	return ship.spawn_crew(Character.pilot_data("P", ship.faction_id, peer, galaxy.ids.next_pilot(), peer, 0))


func _change(score: int, a := ea, b := narn) -> String:
	return FactionScores.change_to(galaxy, a, b, score)


## [param by] hits [param target] with a shot fired now.
func _hit(target: Ship, by: Ship) -> void:
	_land(target, _shot(by))


func _shot(by: Ship) -> Shot:
	var shot := Shot.new(Vector3.ZERO, Vector3.FORWARD, NetworkTime.tick, 1.0, by)
	shot.side = by.faction
	return shot


func _land(target: Ship, shot: Shot) -> void:
	target.take_shot(1.0, shot)


# The one function ---------------------------------------------------------------

func test_it_sets_the_score_and_announces_it() -> void:
	assert_eq(_change(-12, narn, ea), "")
	assert_eq(Hostility.score(ea, narn), -12)
	assert_eq(Hostility.score(b5, narn), -12, "those below too")
	assert_eq(_heard, [[ea.faction_id, narn.faction_id, 0, -12]], "once, the lower ID first")


func test_the_same_score_again_is_no_news() -> void:
	_change(-12)
	_heard.clear()
	assert_eq(_change(-12), "")
	assert_eq(_change(-12, b5), "", "as their own now")
	assert_eq(_heard, [])
	_change(5)
	assert_eq(Hostility.score(b5, narn), -12, "but it stays theirs when the one above moves")


func test_a_score_stays_within_the_limit() -> void:
	_change(-9999)
	assert_eq(Hostility.score(ea, narn), -ScenarioLoader.SCORE_LIMIT)
	_change(Hostility.score(ea, narn) + 9999)
	assert_eq(Hostility.score(ea, narn), ScenarioLoader.SCORE_LIMIT)


func test_a_locked_pair_and_those_below_it_are_refused() -> void:
	galaxy.factions.set_score(raiders, ea, -30)
	galaxy.factions.lock(raiders, ea)
	assert_ne(_change(0, raiders, ea), "")
	assert_ne(_change(0, b5, raiders), "", "below it")
	assert_eq(Hostility.score(raiders, ea), -30)
	assert_eq(Hostility.score(raiders, b5), -30)
	assert_eq(_heard, [])
	assert_eq(_change(10, raiders, narn), "", "others may make peace with them")


func test_a_locked_pair_is_not_moved_through_those_above_it() -> void:
	galaxy.factions.lock(b5, narn)  # With no score of its own.
	assert_ne(_change(-30), "")
	assert_eq(Hostility.score(b5, narn), 0)
	assert_null(galaxy.factions.own_score(ea.faction_id, narn.faction_id), "left as it was")
	galaxy.factions.set_score(b5, narn, -5)
	assert_eq(_change(-30), "", "its own holds it where it is")
	assert_eq(Hostility.score(b5, narn), -5)


func test_one_side_shares_no_score_with_itself() -> void:
	assert_ne(_change(-30, ea, ea), "")
	assert_ne(_change(-30, ea, b5), "")
	assert_ne(_change(-30, b5, ea), "")
	assert_ne(_change(-30, ea, null), "")
	assert_eq(galaxy.factions.scores().size(), 0)


func test_it_does_not_drift() -> void:
	_change(-12)
	await Ticks.run(120, NetworkTime.tick)
	assert_eq(Hostility.score(ea, narn), -12)


func test_a_client_changes_nothing() -> void:
	var client := ENetMultiplayerPeer.new()
	assert_eq(client.create_client("127.0.0.1", 9), OK)
	var api := SceneMultiplayer.new()
	api.multiplayer_peer = client
	get_tree().set_multiplayer(api, galaxy.get_path())
	assert_ne(_change(-30), "")
	ScoreCommands.new(galaxy).faction_score("Earth Alliance", "Narn Regime", "-30")
	assert_eq(Hostility.score(ea, narn), 0)
	client.close()
	get_tree().set_multiplayer(null, galaxy.get_path())


# Saves ------------------------------------------------------------------------

func test_a_changed_score_is_saved() -> void:
	_change(-23)
	_change(7, b5)
	var store := SqliteSaveStore.new()
	assert_eq(store.open(":memory:"), OK)
	assert_eq(WorldSave.save(galaxy, store, 1000), OK)
	var loaded := WorldSave.load_from(store).factions
	store.close()
	assert_eq(loaded.scores(), galaxy.factions.scores())
	assert_eq(Hostility.score(loaded.find_by_name("Earth Alliance"), loaded.find_by_name("Narn Regime")), -23)
	assert_eq(Hostility.score(loaded.find_by_name("Babylon 5"), loaded.find_by_name("Narn Regime")), 7)


# Clients, over a real connection --------------------------------------------------

## A client's galaxy, connected to this one: [Galaxy, its peer], for _disconnect.
func _connect() -> Array:
	var host := ENetMultiplayerPeer.new()
	assert_eq(host.create_server(PORT), OK)
	var api := SceneMultiplayer.new()
	api.multiplayer_peer = host
	get_tree().set_multiplayer(api, galaxy.get_path())
	# As in the game, where the Galaxy is there before its server starts.
	api.peer_connected.connect(galaxy.replicator.send_snapshot)
	return [host]


func _join(ends: Array) -> Galaxy:
	var copy: Galaxy = preload("res://Galaxy.tscn").instantiate()
	copy.name = "Copy%d" % ends.size()
	var peer := ENetMultiplayerPeer.new()
	peer.create_client("127.0.0.1", PORT)
	var api := SceneMultiplayer.new()
	api.multiplayer_peer = peer
	# Before it enters the tree, or its spawners start on this machine's own.
	get_tree().set_multiplayer(api, NodePath("%s/%s" % [get_path(), copy.name]))
	add_child_autofree(copy)
	ends.append(peer)
	assert_true(await _until(func() -> bool: return copy.replicator.has_snapshot()), "joined")
	return copy


func _until(done: Callable) -> bool:
	var give_up := Time.get_ticks_msec() + 5000
	while not done.call() and Time.get_ticks_msec() < give_up:
		await get_tree().process_frame
	return done.call()


func _disconnect(ends: Array, copies: Array) -> void:
	for copy: Galaxy in copies:
		var path := copy.get_path()
		copy.free()
		get_tree().set_multiplayer(null, path)
	get_tree().set_multiplayer(null, galaxy.get_path())
	ends.reverse()
	for peer: ENetMultiplayerPeer in ends:
		peer.close()


func _score_in(copy: Galaxy, a := "Babylon 5", b := "Narn Regime") -> int:
	return Hostility.score(copy.factions.find_by_name(a), copy.factions.find_by_name(b))


func test_clients_hear_of_it_at_once_and_their_hud_with_them() -> void:
	var ends := _connect()
	var copy: Galaxy = await _join(ends)
	assert_eq(_score_in(copy), 0)
	# A Narn ship beside them, as that client has it. The server has it too: the copy tells it so by RPC.
	_ship(narn, ran)
	var place: System = preload("res://systems/system_template.tscn").instantiate()
	place.name = "Ran"
	copy.zones.add_system(place)
	var seen: Ship = Content.instantiate(&"b5:aurora_starfury")
	place.add_ship(seen)
	var mine := copy.factions.find_by_name("Babylon 5")
	seen.faction_id = copy.factions.find_by_name("Narn Regime").faction_id
	assert_eq(ContactBrackets.side_of(seen, mine), ContactBrackets.Side.OTHER)
	_change(-30)
	assert_true(await _until(func() -> bool: return _score_in(copy) == -30), "told")
	assert_eq(ContactBrackets.side_of(seen, mine), ContactBrackets.Side.HOSTILE, "red, the same faction objects")
	_change(-9)
	assert_true(await _until(func() -> bool: return _score_in(copy) == -9), "told")
	assert_eq(ContactBrackets.side_of(seen, mine), ContactBrackets.Side.OTHER)
	# Who joins later gets it as it is now.
	var late: Galaxy = await _join(ends)
	assert_eq(_score_in(late), -9)
	_disconnect(ends, [copy, late])


func test_a_border_that_opens_during_play_is_known_to_clients() -> void:
	# They are told who shares a border whatever the score, so from -20 they need nothing more.
	var narn_home := _system("Narn", narn)
	sol.hyperspace_point = Vector3.ZERO
	narn_home.hyperspace_point = Vector3(200000, 0, 0)
	for s: System in [sol, narn_home]:
		var g: SpaceObject = Content.instantiate(&"b5:jump_gate")
		g.ship_id = galaxy.ids.next_ship()
		g.name = "Gate"
		s.add_object(g)
	var hyperspace: System = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	assert_eq(Hostility.score(ea, narn), 0)
	var rules: Dictionary = WorldReplicator.snapshot_of(galaxy.factions, galaxy.zones).system_rules
	assert_eq(rules[String(hyperspace.name)].borders, [Vector2i(ea.faction_id, narn.faction_id)])


# Fights under way ------------------------------------------------------------------

func test_who_may_shoot_changes_with_the_score_both_ways() -> void:
	var me := _pilot(_ship(b5, ran))
	var them := _ship(narn, ran, Vector3(0, 0, -1000))
	assert_false(Hostility.hostile_to(me, them, false))
	_change(-30)
	assert_true(Hostility.hostile_to(me, them, false))
	_change(-29)
	assert_false(Hostility.hostile_to(me, them, false))


func test_peace_ends_a_fight_under_way() -> void:
	_change(-30)
	var mine := _ship(b5, ran)
	var theirs := _ship(narn, ran, Vector3(0, 0, -1000))
	var me := _pilot(mine)
	var they := _pilot(theirs)
	_hit(mine, theirs)
	_hit(theirs, mine)
	_change(0)
	assert_false(Hostility.hostile_to(me, theirs, false), "what was done in the war is over")
	assert_false(Hostility.hostile_to(they, mine, false))


func test_shots_on_their_way_as_peace_comes_start_no_new_fight() -> void:
	_change(-30)
	var mine := _ship(b5, ran)
	var theirs := _ship(narn, ran, Vector3(0, 0, -1000))
	var me := _pilot(mine)
	var before := _shot(theirs)
	_change(0)
	NetworkTime._tick += FactionScores.TRUCE_TICKS
	var late := _shot(theirs)  # NPCs look whom they fight twice a second, players need to read it.
	NetworkTime._tick += 300
	_land(mine, before)
	_land(mine, late)
	assert_false(Hostility.hostile_to(me, theirs, false))
	_hit(mine, theirs)
	assert_true(Hostility.hostile_to(me, theirs, false), "one fired since is an attack again")


func test_peace_with_one_side_forgives_no_other() -> void:
	_change(-30)
	var mine := _ship(b5, ran)
	var me := _pilot(mine)
	var neutral := _ship(raiders, ran, Vector3(0, 0, -1000))
	_hit(mine, neutral)
	_change(0)
	assert_true(Hostility.hostile_to(me, neutral, false), "it shot at us, and still did")
	_hit(mine, neutral)
	assert_true(Hostility.hostile_to(me, neutral, false))


func test_a_better_score_short_of_a_step_forgives_nothing() -> void:
	var mine := _ship(b5, ran)
	var me := _pilot(mine)
	var theirs := _ship(narn, ran, Vector3(0, 0, -1000))
	_hit(mine, theirs)
	_change(1)  # Somebody traded well.
	assert_true(Hostility.hostile_to(me, theirs, false))
	_hit(mine, theirs)
	assert_true(Hostility.hostile_to(me, theirs, false))


func test_a_clients_hud_forgives_too() -> void:
	# It knows who hit its ship (Guns.announce_attacker), so it must forget it as the server does.
	_change(-30)
	var mine := _ship(b5, ran)
	var me := _pilot(mine)
	var theirs := _ship(narn, ran, Vector3(0, 0, -1000))
	mine.damage_log.hit_by(theirs.ship_id)
	galaxy.replicator._synced = true
	galaxy.replicator._receive_score(ea.faction_id, narn.faction_id, 0)
	assert_eq(ContactBrackets.side_of(theirs, b5, false, me), ContactBrackets.Side.OTHER)


func test_one_out_of_sight_as_peace_comes_is_forgiven_too() -> void:
	# Docked, or beyond a client's fog of war: not in the world there until later.
	_change(-30)
	var mine := _ship(b5, ran)
	var me := _pilot(mine)
	var id := galaxy.ids.next_ship()
	mine.damage_log.hit_by(id)
	_change(0)
	NetworkTime._tick += 300
	var theirs := _ship(narn, ran, Vector3(0, 0, -1000))
	theirs.ship_id = id
	assert_false(Hostility.hostile_to(me, theirs, false))


# Orders held ---------------------------------------------------------------------------

func test_war_takes_back_a_patrol_flown_for_the_other_side() -> void:
	# As Earthforce pilots based at a Jovian station: its air group's, of another faction.
	var station := _ship(narn, ran, Vector3(0, 0, 9000), &"b5:hyperion")
	var mate := _pilot(_ship(narn, ran, Vector3(0, 0, 2000)))
	var guest := _pilot(_ship(b5, ran))
	guest.wing_carrier_id = station.ship_id
	var board := galaxy.state.objectives
	var patrol := board.post(Objective.Type.PATROL, 0, narn.faction_id, 3, {"anchor_ship_id": station.ship_id}, "Patrol")
	assert_eq(board.claim(patrol.id, guest.pilot_id, b5, galaxy.factions, station.ship_id), "")
	assert_eq(board.claim(patrol.id, mate.pilot_id, narn, galaxy.factions, station.ship_id), "")
	_change(-29)
	assert_eq(patrol.claims.size(), 2)
	_change(-30)
	assert_eq(Array(patrol.claims), [mate.pilot_id])


# What commanders remember --------------------------------------------------------------

func test_a_commander_forgets_those_it_made_peace_with() -> void:
	_change(-30)
	var station := _ship(b5, ran, Vector3(0, 0, 9000), &"b5:hyperion")
	var gate: SpaceObject = Content.instantiate(&"b5:jump_gate")
	gate.ship_id = galaxy.ids.next_ship()
	gate.name = "Gate"
	ran.add_object(gate)
	var theirs := _ship(narn, ran)
	station.detected_ships.append(theirs)
	ThreatAssessment.observe(station, 0.0)
	assert_true(b5.contact_memory.has(theirs.ship_id))
	assert_true(ThreatMemory.threats_in(b5, "Ran").has(theirs.ship_id))
	_change(-15)
	ThreatAssessment.observe(station, 1.0)
	assert_eq(b5.contact_memory, {}, "no intercept of it")
	assert_eq(b5.system_threats, {}, "and no help sent against it")
	_change(-30)
	ThreatAssessment.observe(station, 2.0)
	assert_true(b5.contact_memory.has(theirs.ship_id), "war again: seen as hostile at once")


func test_it_remembers_those_it_still_attacks_there() -> void:
	_change(-30)
	var station := _ship(b5, sol, Vector3(0, 0, 9000), &"b5:hyperion")
	var theirs := _ship(narn, sol)
	station.detected_ships.append(theirs)
	ThreatAssessment.observe(station, 0.0)
	station.detected_ships.clear()
	_change(-10)
	ThreatAssessment.observe(station, 1.0)
	assert_true(b5.contact_memory.has(theirs.ship_id), "Sol is Earth's")


func test_hostiles_remembered_in_hyperspace_are_forgotten_too() -> void:
	_change(-30)
	var hyperspace: System = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	var station := _ship(b5, hyperspace, Vector3(0, 0, 9000), &"b5:hyperion")
	station.detected_ships.append(_ship(narn, hyperspace))
	ThreatAssessment.observe(station, 0.0)
	assert_true(ThreatMemory.in_hyperspace(b5))
	_change(-29)  # They share no border, so none fights there.
	ThreatAssessment.observe(station, 1.0)
	assert_false(ThreatMemory.in_hyperspace(b5))


# Docking and trade under way ----------------------------------------------------------

func test_war_takes_back_a_clearance_and_says_so() -> void:
	var station := _ship(b5, ran, Vector3(0, 0, 9000), &"b5:babylon_5")
	var visitor := _ship(narn, ran)
	_pilot(visitor, 1)  # This machine's own player.
	assert_not_null(station.deck.request_dock(visitor))
	station.deck.tell_pilots()
	assert_eq(visitor.comms.dock_status.state, "cleared")
	_change(-30)
	station.deck.update(NetworkTime.tick)
	assert_null(station.deck.cleared_lane(visitor), "others may have the bay")
	assert_eq(visitor.comms.dock_status.state, "refused")
	assert_string_contains(visitor.comms.dock_status.reason, "hostile")
	_change(0)
	assert_eq(DockingPolicy.request_refusal(station, visitor), "", "peace: it may ask again")


func test_war_empties_the_queue_of_them_too() -> void:
	var station := _ship(b5, ran, Vector3(0, 0, 9000), &"b5:babylon_5")
	station.deck.request_dock(_ship(b5, ran))
	var visitor := _ship(narn, ran)
	station.deck.request_dock(visitor)
	assert_eq(station.deck.place_in_queue(visitor), 1)
	_change(-30)
	station.deck.update(NetworkTime.tick)
	assert_eq(station.deck.place_in_queue(visitor), 0)


func test_a_visitor_caught_aboard_by_war_may_only_leave() -> void:
	var station := _ship(b5, ran, Vector3(0, 0, 9000), &"b5:babylon_5")
	var visitor := station.spawn_crew(Character.pilot_data("G'Kar", narn.faction_id, 1, galaxy.ids.next_pilot(), 1, 0))
	var public := station.get_node("Consoles").get_children().filter(
			func(c: Node) -> bool: return c is Console and (c as Console).is_public())
	assert_gt(public.size(), 1, "a ready room and something to buy at")
	for console: Console in public:
		assert_eq(console.refusal(visitor), "", "%s in peace" % console.name)
	_change(-30)
	for console: Console in public:
		var way_out := console.get_capability(HangarCapability) != null
		assert_eq(console.refusal(visitor) == "", way_out, "%s in war" % console.name)


func test_trade_stops_and_resumes_with_the_score() -> void:
	var station := _ship(b5, ran, Vector3(0, 0, 9000), &"b5:babylon_5")
	var market := station.get_component(Market) as Market
	var visitor := station.spawn_crew(Character.pilot_data("G'Kar", narn.faction_id, 1, galaxy.ids.next_pilot(), 1, 0))
	assert_true(market.serves(visitor))
	_change(-30)
	assert_false(market.serves(visitor))
	_change(-29)
	assert_true(market.serves(visitor))


# The host's command ------------------------------------------------------------------

func _say(a := "", b := "", score := "") -> String:
	return ScoreCommands.new(galaxy).answer(a, b, score)


func test_the_command_sets_a_score_and_says_whom_it_covers() -> void:
	galaxy.factions.set_score(b5, narn, 5)
	var colonies := galaxy.factions.create("Jovian Colonies", true, false, ea)
	var text := _say("earth alliance", "Narn Regime", "-20")
	assert_eq(Hostility.score(ea, narn), -20)
	assert_string_contains(text, "Earth Alliance and Narn Regime: -20")
	assert_string_contains(text, "It was 0")
	assert_string_contains(text, "Changed with it: Narn Regime and Jovian Colonies")
	assert_string_contains(text, "Not covered by it: Babylon 5 and Narn Regime (5)")
	assert_eq(Hostility.score(colonies, narn), -20)
	assert_eq(_heard.size(), 1)


func test_the_command_shows_where_a_score_comes_from() -> void:
	_change(-20)
	galaxy.factions.set_score(raiders, ea, -30)
	galaxy.factions.lock(raiders, ea)
	assert_string_contains(_say("Babylon 5", "Narn Regime"), "-20")
	assert_string_contains(_say("Babylon 5", "Narn Regime"), "from Earth Alliance and Narn Regime")
	assert_string_contains(_say("Babylon 5", "Raiders"), "locked")
	var all := _say()
	assert_string_contains(all, "Earth Alliance and Narn Regime: -20")
	assert_string_contains(all, "Earth Alliance and Raiders: -30, war everywhere (locked)")
	assert_false(all.contains("Babylon 5"), "it has none of its own")
	var one := _say("Babylon 5")
	assert_string_contains(one, "Babylon 5 and Narn Regime: -20")
	assert_string_contains(one, "Babylon 5 and Raiders: -30")
	assert_false(one.contains("Earth Alliance: "), "its own side")
	assert_eq(_heard.size(), 1, "looking changes nothing")


func test_the_command_shows_a_score_above_a_locked_pair() -> void:
	_change(-15)
	galaxy.factions.lock(b5, narn)
	assert_string_contains(_say("Earth Alliance", "Narn Regime"), "-15")


func test_the_command_shows_nothing_set() -> void:
	assert_string_contains(_say(), "neutral")
	assert_string_contains(_say("Earth Alliance", "Narn Regime"), "0")


func test_the_command_refuses_bad_input() -> void:
	galaxy.factions.lock(raiders, ea)
	assert_string_contains(_say("Vorlons"), "No faction called \"Vorlons\"")
	assert_string_contains(_say("Earth Alliance", "Vorlons", "-30"), "Vorlons")
	for bad: String in ["lots", "-10.5", "101", "-101", "99999999999999999999", "--3"]:
		assert_string_contains(_say("Earth Alliance", "Narn Regime", bad), "is no score")
	assert_string_contains(_say("Earth Alliance", "Babylon 5", "-30"), "one side")
	assert_string_contains(_say("Earth Alliance", "Babylon 5"), "one side")
	assert_string_contains(_say("Babylon 5", "Raiders", "0"), "locked")
	galaxy.factions.create("narn regime")
	assert_string_contains(_say("NARN REGIME", "Earth Alliance", "1"), "several")
	assert_eq(galaxy.factions.scores().size(), 0)
	assert_eq(_heard, [])
	galaxy.active_galaxy = false
	assert_string_contains(_say(), "No world")


func test_the_command_as_typed() -> void:
	# As the console reads a line: quotes round names, and a number that is text here.
	var commands := ScoreCommands.new(galaxy)
	commands.register()
	LimboConsole.execute_command("faction_score \"Narn Regime\" \"Earth Alliance\" -20", true)
	assert_eq(Hostility.score(ea, narn), -20)
	LimboConsole.execute_command("faction_score", true)
	LimboConsole.unregister_command("faction_score")
