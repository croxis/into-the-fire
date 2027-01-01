extends GutTest
## The commander's patrol: from the threat to its ship (0 for now), doctrine
## says how many fighters it wants out; it keeps one patrol posting with that
## many slots. Only pilots who accepted it count (a fighter out without
## accepting it doesn't). Fewer wanted: it recalls the surplus with DOCK
## orders, NPCs first.

var galaxy: Galaxy
var system: System
var b5: Faction
var aircrew: Faction
var narn: Faction


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	aircrew = galaxy.factions.create("Aircrew", true, false, b5)
	narn = galaxy.factions.create("Narn Regime")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func _ship(id: StringName, faction: Faction, x := 0.0, pilot := "") -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.faction_id = faction.faction_id
	ship.position = Vector3(x, 0, 0)
	if pilot:
		ship.spawn_crew(Character.pilot_data(pilot, faction.faction_id, 0, galaxy.ids.next_pilot()))
	return ship


func test_no_threat_without_hostile_contacts() -> void:
	var station := _ship(&"b5:hyperion", b5)
	assert_eq(ThreatAssessment.threat_to(station, 0.0), 0.0, "nothing seen, nothing remembered")


func test_fighters_out_are_own_side_crewed_fighters_in_the_radius() -> void:
	var anchor := _ship(&"b5:hyperion", b5)
	anchor.is_capital = true
	var near := _ship(&"b5:aurora_starfury", aircrew, 5000, "Alpha 1")
	_ship(&"b5:aurora_starfury", aircrew, 25000, "Alpha 2")  # Too far out.
	_ship(&"b5:aurora_starfury", aircrew, 3000)  # Nobody aboard.
	_ship(&"b5:aurora_starfury", narn, 4000, "Narn 1")  # Not our side.
	var other_capital := _ship(&"b5:hyperion", b5, 6000)
	other_capital.is_capital = true
	assert_eq(CommanderPatrol.fighters_out(anchor, 20000.0), [near])


func test_a_patrol_is_posted_for_the_fighters_missing() -> void:
	var anchor := _ship(&"b5:hyperion", b5)
	anchor.is_capital = true
	_ship(&"b5:aurora_starfury", aircrew, 5000, "Alpha 1")
	var board := galaxy.state.objectives
	var posting := CommanderPatrol.keep_patrol_posted(board, 7, anchor, 3, 20000.0)
	assert_not_null(posting)
	assert_eq(posting.type, Objective.Type.PATROL)
	assert_eq(posting.audience, Objective.Audience.POSTED)
	assert_eq(posting.faction_id, b5.faction_id, "for the station's side, below it too")
	assert_eq(posting.issuer_id, 7)
	assert_eq(posting.slots, 3, "3 wanted: a fighter out without accepting the patrol doesn't count (owner)")
	assert_eq(posting.params.anchor_ship_id, anchor.ship_id)
	assert_eq(posting.params.system, "epsilon")
	assert_eq(posting.params.route, PatrolRoute.pick(anchor, 20000.0), "the Hyperion's own route")
	assert_has(board.open_for(aircrew, galaxy.factions), posting)


func test_the_commander_keeps_one_posting() -> void:
	var anchor := _ship(&"b5:hyperion", b5)
	var board := galaxy.state.objectives
	var first := CommanderPatrol.keep_patrol_posted(board, 7, anchor, 3, 20000.0)
	var again := CommanderPatrol.keep_patrol_posted(board, 7, anchor, 3, 20000.0)
	assert_eq(again, first)
	assert_eq(board.issued_by(7).size(), 1)


func test_claimed_slots_count_whether_or_not_their_fighters_are_out_yet() -> void:
	var anchor := _ship(&"b5:hyperion", b5)
	var board := galaxy.state.objectives
	var posting := CommanderPatrol.keep_patrol_posted(board, 7, anchor, 3, 20000.0)
	var pilot_id := galaxy.ids.next_pilot()
	board.claim(posting.id, pilot_id, aircrew, galaxy.factions)
	# The claimant has launched and is out: still one of the three, not a fourth.
	var out := _ship(&"b5:aurora_starfury", aircrew, 5000)
	out.spawn_crew(Character.pilot_data("Alpha 1", aircrew.faction_id, 0, pilot_id))
	CommanderPatrol.keep_patrol_posted(board, 7, anchor, 3, 20000.0)
	assert_eq(posting.slots, 3)


func test_more_wanted_adds_slots() -> void:
	var anchor := _ship(&"b5:hyperion", b5)
	var board := galaxy.state.objectives
	var posting := CommanderPatrol.keep_patrol_posted(board, 7, anchor, 3, 20000.0)
	CommanderPatrol.keep_patrol_posted(board, 7, anchor, 5, 20000.0)
	assert_eq(posting.slots, 5)


## Three fighters out on [param anchor]'s patrol, each pilot holding a claim.
func _patrol_of_three(anchor: Ship) -> Dictionary:
	var board := galaxy.state.objectives
	var posting := CommanderPatrol.keep_patrol_posted(board, 7, anchor, 3, 20000.0)
	var pilots: Array[Character] = []
	for i in 3:
		var fighter := _ship(&"b5:aurora_starfury", aircrew, 3000 + i * 1000, "Alpha %d" % (i + 1))
		var pilot: Character = fighter.get_crew()[0]
		board.claim(posting.id, pilot.pilot_id, aircrew, galaxy.factions)
		pilots.append(pilot)
	return {"posting": posting, "pilots": pilots}


func test_fewer_wanted_recalls_the_surplus() -> void:
	# Docking exists, so the commander may now send fighters home (owner).
	var anchor := _ship(&"b5:hyperion", b5)
	var board := galaxy.state.objectives
	var patrol := _patrol_of_three(anchor)
	var posting: Objective = patrol.posting
	CommanderPatrol.keep_patrol_posted(board, 7, anchor, 1, 20000.0)
	assert_eq(posting.slots, 1, "the posting shrinks to what is wanted")
	assert_eq(posting.claims.size(), 1, "one stays on patrol")
	var recalled := 0
	for pilot: Character in patrol.pilots:
		var orders := board.assigned_to(pilot.pilot_id)
		if pilot.pilot_id in posting.claims:
			assert_eq(orders, [], "%s keeps patrolling" % pilot.name)
		else:
			recalled += 1
			assert_eq(orders.size(), 1, "%s is ordered home" % pilot.name)
			assert_eq(orders[0].type, Objective.Type.DOCK)
			assert_eq(orders[0].params.carrier_id, anchor.ship_id)
	assert_eq(recalled, 2)
	CommanderPatrol.keep_patrol_posted(board, 7, anchor, 1, 20000.0)
	assert_eq(board.issued_by(7).filter(func(o: Objective) -> bool: return o.type == Objective.Type.DOCK).size(), 2,
			"recalled once, not again each second")


func test_npcs_are_recalled_before_players() -> void:
	var anchor := _ship(&"b5:hyperion", b5)
	var board := galaxy.state.objectives
	var patrol := _patrol_of_three(anchor)
	var player: Character = patrol.pilots[0]
	player._player_pilot_id = 42  # Alpha 1 is a player.
	CommanderPatrol.keep_patrol_posted(board, 7, anchor, 1, 20000.0)
	assert_has((patrol.posting as Objective).claims, player.pilot_id, "the player keeps flying")
	assert_eq(board.assigned_to(player.pilot_id), [])


func test_a_fighter_out_without_accepting_displaces_nobody() -> void:
	# Playtest 2026-11-29: a player flying near Babylon 5 counted as one of its
	# patrol, so an NPC was sent home. Only those who accepted the patrol count.
	var anchor := _ship(&"b5:hyperion", b5)
	var board := galaxy.state.objectives
	var patrol := _patrol_of_three(anchor)
	_ship(&"b5:aurora_starfury", aircrew, 4000, "Player out flying")
	CommanderPatrol.keep_patrol_posted(board, 7, anchor, 3, 20000.0)
	assert_eq((patrol.posting as Objective).claims.size(), 3, "nobody recalled")
	assert_eq(board.issued_by(7).filter(func(o: Objective) -> bool: return o.type == Objective.Type.DOCK), [])


func test_the_babylon_5_commander_posts_a_patrol_in_pve() -> void:
	# The whole chain: the scenario seats Commander Jeffrey Sinclair at StationCommand, its
	# Command capability runs the commander tree, and the tree posts a patrol of
	# 3 on Babylon 5's own Inner route, for its air group. PvE: its first wave
	# is 30 s away.
	var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
	world.scenario_id = &"b5:pve"
	add_child_autofree(world)
	assert_true(world.start_new_world())
	await wait_physics_frames(3)
	var postings := world.state.objectives.open_for(world.factions.find_by_name("Babylon 5"), world.factions)
	assert_eq(postings.size(), 2, "the NPCs' patrol and the players'")
	if postings.is_empty():
		return
	var patrol := postings[0]
	assert_eq(patrol.type, Objective.Type.PATROL)
	assert_eq(patrol.slots, 3, "3 fighters at no threat")
	assert_false(patrol.is_for_players())
	assert_true(postings[1].is_for_players())
	assert_eq(patrol.params.route.size(), 5, "Babylon 5's Inner route")
	await wait_physics_frames(3)
	assert_eq(world.state.objectives.size(), 2, "still two, a second later or not")


func test_none_wanted_stands_the_patrol_down() -> void:
	var anchor := _ship(&"b5:hyperion", b5)
	var board := galaxy.state.objectives
	var patrol := _patrol_of_three(anchor)
	assert_null(CommanderPatrol.keep_patrol_posted(board, 7, anchor, 0, 20000.0))
	assert_eq((patrol.posting as Objective).state, Objective.State.CANCELLED)
	assert_eq(board.issued_by(7).filter(func(o: Objective) -> bool: return o.type == Objective.Type.DOCK).size(), 3,
			"everyone ordered home")


func test_standing_down_orders_home_only_those_out_flying() -> void:
	# 2026-12-30: patrols now shrink after every raid. A pilot who took it but is still
	# aboard only lets go: a DOCK order kept there would pull them home from their next flight.
	var anchor := _ship(&"b5:hyperion", b5)
	var board := galaxy.state.objectives
	var posting := CommanderPatrol.keep_patrol_posted(board, 7, anchor, 2, 20000.0)
	var out: Character = _ship(&"b5:aurora_starfury", aircrew, 3000, "Alpha 1").get_crew()[0]
	var aboard := anchor.spawn_crew(Character.pilot_data("Alpha 2", aircrew.faction_id, 0, galaxy.ids.next_pilot()))
	for pilot: Character in [out, aboard]:
		board.claim(posting.id, pilot.pilot_id, aircrew, galaxy.factions)
	anchor.deck.queue_launch(aboard)
	assert_eq(anchor.deck.launches_waiting(), 1)
	CommanderPatrol.keep_patrol_posted(board, 7, anchor, 1, 20000.0)
	assert_eq(anchor.deck.launches_waiting(), 0, "nor launches later with nothing to do")
	assert_eq(posting.claims, [out.pilot_id] as Array[int], "who hasn't launched is let go first")
	assert_eq(board.assigned_to(aboard.pilot_id), [])
	CommanderPatrol.keep_patrol_posted(board, 7, anchor, 0, 20000.0)
	assert_eq(board.assigned_to(out.pilot_id).size(), 1, "ordered home")
