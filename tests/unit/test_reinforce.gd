extends GutTest
## NPC hyperspace travel, slice 6 (owner, 2026-12-16 and 2026-12-22): a
## commander remembers which of its side's other systems had hostiles
## (ThreatMemory: longer than a contact's 60 s ghost), and when they outnumber
## the fighters there posts one REINFORCE for its carrier's air group
## (CommanderReinforce). Its pilots launch, travel there, hunt the hostiles from
## where they were last seen, and come home (TRAVEL, DOCK) once the threat is gone.

const TreeRunner := preload("res://tests/unit/tree_runner.gd")

const HOME_POINT := Vector3(10000, 2000, -5000)
const AWAY_POINT := HOME_POINT + Vector3(0, 0, -60000)
const ISSUER := 77

var galaxy: Galaxy
var home: System
var away: System
var hyperspace: System
var ea: Faction
var b5: Faction
var raiders: Faction
var carrier: Ship
var sentinel: Ship  # The side's ship in the other system: its eyes there.
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.state.world_seed = 1234
	ea = galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	raiders = galaxy.factions.create("Raiders")
	galaxy.factions.set_score(raiders, ea, -30)
	home = _system("Home", HOME_POINT)
	away = _system("Away", AWAY_POINT)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	carrier = _ship(home, &"b5:hyperion", b5, Vector3(0, 0, 30000))
	carrier.is_capital = true
	sentinel = _ship(away, &"b5:hyperion", ea, Vector3(0, 0, 30000))
	sentinel.is_capital = true


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _system(title: String, point: Vector3) -> System:
	var s: System = preload("res://systems/system_template.tscn").instantiate()
	s.name = title
	s.hyperspace_point = point
	galaxy.zones.add_system(s)
	var g: SpaceObject = Content.instantiate(&"b5:jump_gate")
	g.ship_id = galaxy.ids.next_ship()
	g.name = "Gate"
	s.add_object(g)
	return s


func _ship(zone: System, id: StringName, faction: Faction, at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	zone.add_ship(ship)
	ship.faction_id = faction.faction_id
	ship.place(Transform3D(Basis(), at))
	return ship


func _gate(zone: System) -> SpaceObject:
	return ThreatMemory.gate_of(zone)


## Hostile [param id] remembered in [param zone] at [param at], as if seen at [param now].
func _threat(id: int, now := 0.0, at := Vector3(0, 0, 31000), zone: System = away) -> void:
	var local := PatrolRoute.anchor_frame(_gate(zone)).affine_inverse() * at
	b5.system_threats.get_or_add(String(zone.name), {})[id] = {"seen": now, "local": local}


func _threats(count: int) -> void:
	for i in count:
		_threat(900 + i)


## [param count] idle fighter pilots of [param ship]'s air group, aboard it.
func _pilots(ship: Ship, count: int) -> Array[Character]:
	var out: Array[Character] = []
	for i in count:
		var c := ship.spawn_crew(Character.pilot_data("Pilot %d" % i, ship.faction_id, 1, galaxy.ids.next_pilot()))
		galaxy.state.air_groups.add(ship.ship_id, "Zeta Wing", c.pilot_id)
		galaxy.state.air_groups.tag(c)
		out.append(c)
	return out


## An NPC of the carrier's air group at a Starfury's helm in [param zone].
func _flying(zone: System, at: Vector3) -> Character:
	var fighter := _ship(zone, &"b5:aurora_starfury", b5, at)
	var pilot := fighter.spawn_crew(Character.pilot_data("Zeta 1", b5.faction_id, 1, galaxy.ids.next_pilot()))
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", pilot.pilot_id)
	galaxy.state.air_groups.tag(pilot)
	assert_true((fighter.get_node("Consoles/Cockpit") as Console).occupy(pilot), "at the helm")
	return pilot


func _post(most := 2, now := 0.0) -> Array[Objective]:
	return CommanderReinforce.keep_posted(galaxy.state.objectives, ISSUER, carrier, most, now)


func _types_for(pilot: Character) -> Array:
	return galaxy.state.objectives.assigned_to(pilot.pilot_id).map(
			func(o: Objective) -> Objective.Type: return o.type)


# Remembering ---------------------------------------------------------------------

func test_a_hostile_seen_in_another_system_is_remembered_after_its_ghost_fades() -> void:
	var raider := _ship(away, &"b5:raider_fighter", raiders, Vector3(0, 0, 32000))
	sentinel.sensor_check(raider)
	assert_has(sentinel.detected_ships, raider, "in sensor range")
	ThreatAssessment.observe(carrier, 0.0)
	assert_eq(b5.system_threats.get("Away", {}).keys(), [raider.ship_id])
	sentinel.detected_ships.clear()
	ThreatAssessment.observe(carrier, ThreatAssessment.MEMORY_SECONDS + 1.0)
	assert_false(b5.contact_memory.has(raider.ship_id), "the ghost has faded")
	assert_true(b5.system_threats["Away"].has(raider.ship_id), "the system still had hostiles")
	ThreatAssessment.observe(carrier, ThreatMemory.FORGET_SECONDS + 1.0)
	assert_false(b5.system_threats.has("Away"), "too long ago to matter")


func test_nothing_unseen_is_remembered() -> void:
	_ship(away, &"b5:raider_fighter", raiders, Vector3(0, 0, 60000))
	ThreatAssessment.observe(carrier, 0.0)
	assert_eq(b5.system_threats, {})


func test_a_hostile_seen_destroyed_is_forgotten_but_one_lost_unseen_is_not() -> void:
	_threat(900, 0.0)  # No such ship in the world: destroyed.
	ThreatAssessment.observe(carrier, 10.0)
	assert_false(b5.system_threats.has("Away"), "seen moments before: its side saw it go")
	_threat(900, 0.0)
	ThreatAssessment.observe(carrier, 100.0)
	assert_true(b5.system_threats.has("Away"), "nobody was watching: it may still be there")


func test_a_hostile_that_moves_on_is_a_threat_only_where_it_is_now() -> void:
	var raider := _ship(home, &"b5:raider_fighter", raiders, Vector3(0, 0, 32000))
	_threat(raider.ship_id)
	carrier.sensor_check(raider)
	ThreatAssessment.observe(carrier, 1.0)
	assert_false(b5.system_threats.has("Away"))
	assert_true(b5.system_threats["Home"].has(raider.ship_id))


func test_a_hostile_out_of_reach_of_the_gate_is_no_call_for_help() -> void:
	# Sandbox's Europa is hours from Sol's gate: nobody could get there.
	var far := Vector3(ThreatMemory.REACH + 50000.0, 0, 0)
	sentinel.place(Transform3D(Basis(), far))
	var raider := _ship(away, &"b5:raider_fighter", raiders, far + Vector3(0, 0, 2000))
	sentinel.sensor_check(raider)
	ThreatAssessment.observe(carrier, 0.0)
	assert_true(b5.contact_memory.has(raider.ship_id), "seen")
	assert_eq(b5.system_threats, {})


# Posting --------------------------------------------------------------------------

func test_doctrine_sends_no_reinforcements_by_default_and_babylon_5_a_pair() -> void:
	assert_eq(FactionDoctrine.new().reinforce_fighters, 0)
	for f in (load(Content.path_of(&"b5:sandbox")) as Scenario).factions:
		if f.name == "Babylon 5":
			assert_eq(f.doctrine.reinforce_fighters, 2)


func test_outnumbered_fighters_there_draw_one_posting_for_the_air_group() -> void:
	_pilots(carrier, 4)
	_pilots(sentinel, 2)
	_threats(2)
	assert_eq(_post(), [] as Array[Objective], "two against two: not outnumbered")
	_threats(3)
	var posted := _post()
	assert_eq(posted.size(), 1)
	var o := posted[0]
	assert_eq(o.type, Objective.Type.REINFORCE)
	assert_eq(o.audience, Objective.Audience.POSTED)
	assert_eq(o.slots, 1, "as many as they are short")
	assert_eq(o.params.get("system"), "Away")
	assert_eq(o.params.get("home"), "Home")
	assert_eq(o.params.get("anchor_ship_id"), carrier.ship_id)
	assert_eq(_post(), posted, "kept, not posted again")
	_threats(8)
	assert_eq(_post()[0].slots, 2, "more hostiles, more fighters, up to doctrine's")


func test_defenders_too_far_from_the_threat_do_not_count() -> void:
	_pilots(carrier, 4)
	_pilots(sentinel, 3)
	_threat(900, 0.0, Vector3(80000, 0, 0))
	assert_eq(_post().size(), 1)


func test_fighters_flying_there_count_but_not_the_reinforcements_themselves() -> void:
	_pilots(carrier, 4)
	_threats(2)
	var posting := _post()[0]
	var pilot := _flying(away, Vector3(0, 0, 29000))
	assert_eq(CommanderReinforce.shortfall(galaxy, b5, away, carrier.ship_id), 1, "one more fighter there")
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, b5, galaxy.factions)
	assert_eq(CommanderReinforce.shortfall(galaxy, b5, away, carrier.ship_id), 2, "it was sent: still short without it")


func test_the_home_patrol_keeps_its_pilots_first() -> void:
	_pilots(carrier, 3)
	CommanderPatrol.keep_patrol_posted(galaxy.state.objectives, ISSUER, carrier, 3, 20000.0)
	_threats(3)
	assert_eq(_post(), [] as Array[Objective], "all three are wanted at home")
	_pilots(carrier, 1)
	assert_eq(_post()[0].slots, 1, "one to spare")


func test_not_for_its_own_system_nor_one_its_side_has_nothing_in() -> void:
	_pilots(carrier, 4)
	_threat(900, 0.0, Vector3(0, 0, 31000), home)
	assert_eq(_post(), [] as Array[Objective], "its own: intercepts answer that")
	_threats(3)
	sentinel.faction_id = raiders.faction_id
	assert_eq(_post(), [] as Array[Objective], "nothing of its side's there")
	_gate(away).faction_id = ea.faction_id
	assert_eq(_post().size(), 1, "a gate is something")


func test_with_too_few_to_go_round_the_worse_off_system_comes_first() -> void:
	var third := _system("Third", HOME_POINT + Vector3(60000, 0, 0))
	NavBeacons.place_all(galaxy)
	_gate(third).faction_id = ea.faction_id
	_pilots(carrier, 1)
	_threat(800, 0.0, Vector3(0, 0, 31000), third)
	_threats(2)
	var posted := _post()
	assert_eq(posted.size(), 1)
	assert_eq(posted[0].params.get("system"), "Away")


func test_the_threat_gone_its_pilots_are_sent_home() -> void:
	_pilots(carrier, 2)
	_threats(3)
	var posting := _post()[0]
	var pilot := _flying(away, Vector3(0, 0, 29000))
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, b5, galaxy.factions)
	b5.system_threats.clear()
	assert_eq(_post(), [] as Array[Objective])
	assert_eq(posting.state, Objective.State.CANCELLED)
	assert_eq(_types_for(pilot), [Objective.Type.TRAVEL, Objective.Type.DOCK])
	for o in galaxy.state.objectives.assigned_to(pilot.pilot_id):
		assert_eq(o.params.get("destination", o.params.get("system")), "Home", "home, not where it was sent")


func test_not_yet_launched_they_just_let_go() -> void:
	var pilot := _pilots(carrier, 2)[0]
	_threats(3)
	var posting := _post()[0]
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, b5, galaxy.factions)
	b5.system_threats.clear()
	_post()
	assert_eq(galaxy.state.objectives.claimed_by(pilot.pilot_id), [] as Array[Objective])
	assert_eq(_types_for(pilot), [])


func test_the_commander_tree_posts_reinforcements() -> void:
	var tree: BehaviorTree = load("res://ai/roles/command.tres")
	var scripts := []
	for i in tree.root_task.get_child_count():
		scripts.append(tree.root_task.get_child(i).get_script())
	assert_has(scripts, preload("res://ai/tasks/command/post_reinforcements.gd"))


# Going ---------------------------------------------------------------------------

func test_the_air_group_takes_it_whatever_its_faction_and_launches_for_it() -> void:
	var pilot := _pilots(carrier, 2)[0]
	_threats(3)
	var posting := _post()[0]
	assert_true(CrewOrders.can_do(pilot, posting))
	assert_has(ObjectiveBoard.AIR_GROUP_TYPES, Objective.Type.REINFORCE)
	assert_true(CrewOrders.claim_posted(pilot, galaxy))
	assert_eq(CrewOrders.held_claim(pilot, galaxy), posting)
	assert_ne(CrewOrders.launch_for_orders(pilot, galaxy), "nothing to fly out for")


func test_the_pilot_tree_reinforces_after_travel_and_before_other_orders() -> void:
	var act: BTTask = (load("res://ai/roles/pilot.tres") as BehaviorTree).root_task.get_child(1)
	var branch: BTTask = act.get_child(4)
	assert_true(branch is BTDynamicSequence, "a fight still interrupts it")
	assert_eq(branch.get_child(0).get_script(), preload("res://ai/tasks/reinforce/has_reinforce_order.gd"))
	assert_eq((branch.get_child(1) as BTSubtree).subtree.resource_path, "res://ai/trees/reinforce.tres")


func test_the_reinforce_tree_uses_the_travel_tree_itself() -> void:
	var root: BTTask = (load("res://ai/trees/reinforce.tres") as BehaviorTree).root_task
	assert_true(root is BTDynamicSelector)
	assert_eq(root.get_child(0).get_script(), preload("res://ai/tasks/travel/ride_in.gd"), "hands off while riding out")
	assert_eq((root.get_child(2) as BTSubtree).subtree.resource_path, "res://ai/trees/travel.tres", "no copy of its legs")


## The pilot tree's reinforce branch for [param pilot], who holds the posting.
func _hunter(pilot: Character) -> TreeRunner:
	var posting := _post()[0]
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, b5, galaxy.factions)
	var act: BTTask = (load("res://ai/roles/pilot.tres") as BehaviorTree).root_task.get_child(1)
	var tree := BehaviorTree.new()
	tree.root_task = act.get_child(4).clone()
	return TreeRunner.of(tree, pilot)


func test_at_home_it_heads_for_the_gate() -> void:
	_pilots(carrier, 2)
	_threats(3)
	var pilot := _flying(home, Vector3(0, 0, 25000))
	var runner := _hunter(pilot)
	runner.tick(3)
	assert_eq(runner.status, BT.RUNNING)
	assert_almost_eq(pilot.ai_pilot.current_target(), NpcTravel.approach_point(_gate(home)), Vector3.ONE)


func test_there_it_flies_to_where_the_hostile_was_last_seen() -> void:
	_pilots(carrier, 2)
	_threats(3)
	var pilot := _flying(away, Vector3(0, 0, 10000))
	var runner := _hunter(pilot)
	runner.tick(3)
	assert_eq(runner.status, BT.RUNNING)
	assert_almost_eq(pilot.ai_pilot.current_target(), Vector3(0, 0, 31000), Vector3.ONE)
	# The gate rides rails round Io: what was seen beside it moves with it.
	_gate(away).global_position += Vector3(5000, 0, 0)
	assert_almost_eq(pilot.ai_pilot.current_target(), Vector3(5000, 0, 31000), Vector3.ONE)


func test_seen_again_elsewhere_it_follows() -> void:
	_pilots(carrier, 2)
	_threats(3)
	var pilot := _flying(away, Vector3(0, 0, 10000))
	var runner := _hunter(pilot)
	runner.tick(3)
	_threat(900, 5.0, Vector3(20000, 0, 0))
	runner.tick(2)
	assert_almost_eq(pilot.ai_pilot.current_target(), Vector3(20000, 0, 0), Vector3.ONE)


func test_nothing_there_it_searches_round_about_then_goes_home() -> void:
	_pilots(carrier, 2)
	_threat(900)
	var pilot := _flying(away, Vector3(0, 0, 10000))
	var runner := _hunter(pilot)
	var visited := []
	for i in 20:
		runner.tick(3)
		if not b5.system_threats.has("Away"):
			break
		var at := pilot.ai_pilot.current_target()
		visited.append(at)
		pilot.current_ship.place(Transform3D(Basis(), at))
	assert_eq(visited.size(), HuntSearch.legs(Vector3.ZERO).size(), "each point once")
	for at: Vector3 in visited.slice(1):
		assert_almost_eq(at.distance_to(Vector3(0, 0, 31000)), HuntSearch.RADIUS, 1.0)
	assert_false(b5.system_threats.has("Away"), "searched: no longer a threat")
	assert_eq(_types_for(pilot), [Objective.Type.TRAVEL, Objective.Type.DOCK], "home")


func test_one_place_searched_it_goes_on_to_the_next() -> void:
	_pilots(carrier, 2)
	_threat(900, 1.0)
	_threat(901, 0.0, Vector3(60000, 0, 0))
	var pilot := _flying(away, Vector3(0, 0, 10000))
	var runner := _hunter(pilot)
	for i in HuntSearch.legs(Vector3.ZERO).size():
		runner.tick(3)
		pilot.current_ship.place(Transform3D(Basis(), pilot.ai_pilot.current_target()))
	runner.tick(3)
	assert_eq(b5.system_threats["Away"].keys(), [901])
	assert_almost_eq(pilot.ai_pilot.current_target(), Vector3(60000, 0, 0), Vector3.ONE)


func test_a_recalled_player_is_only_told_to_dock() -> void:
	# TRAVEL is carried out by the NPC tree: a player's would never complete.
	_pilots(carrier, 2)
	_threats(3)
	var posting := _post()[0]
	var pilot := _flying(away, Vector3(0, 0, 29000))
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, b5, galaxy.factions)
	pilot._player_pilot_id = pilot.pilot_id
	HyperspacePatrol.send_home(galaxy, posting, pilot.pilot_id)
	assert_eq(_types_for(pilot), [Objective.Type.DOCK])


# Review findings -----------------------------------------------------------------

func test_none_are_sent_where_the_gate_is_gone() -> void:
	_pilots(carrier, 4)
	_threats(3)
	_gate(away).free()
	assert_eq(_post(), [] as Array[Objective], "no way out again")


func test_the_gate_gone_while_there_the_order_is_called_off_not_completed() -> void:
	_pilots(carrier, 2)
	_threats(3)
	var pilot := _flying(away, Vector3(0, 0, 10000))
	var runner := _hunter(pilot)
	var posting := CommanderReinforce.order_for(pilot, galaxy)
	runner.tick(2)
	_gate(away).free()
	runner.tick(2)
	assert_eq(posting.state, Objective.State.CANCELLED)
	assert_eq(_types_for(pilot), [Objective.Type.TRAVEL, Objective.Type.DOCK])


func test_an_absent_player_the_ai_flies_is_sent_all_the_way_home() -> void:
	_pilots(carrier, 2)
	_threats(3)
	var posting := _post()[0]
	var pilot := _flying(away, Vector3(0, 0, 29000))
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, b5, galaxy.factions)
	pilot._player_pilot_id = pilot.pilot_id
	pilot.ai_flies = true
	HyperspacePatrol.send_home(galaxy, posting, pilot.pilot_id)
	assert_eq(_types_for(pilot), [Objective.Type.TRAVEL, Objective.Type.DOCK])
	pilot.pilot_rejoined(1)
	assert_eq(_types_for(pilot), [], "their player flies where they like")


func test_a_dead_pilots_place_opens_again() -> void:
	_pilots(carrier, 2)
	_threats(3)
	var posting := _post()[0]
	var pilot := _flying(away, Vector3(0, 0, 29000))
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, b5, galaxy.factions)
	pilot.free()
	_post()
	assert_eq(posting.claims.size(), 0)


func test_a_new_commander_takes_over_the_posting() -> void:
	_pilots(carrier, 4)
	_threats(3)
	var posting := _post()[0]
	var kept := CommanderReinforce.keep_posted(galaxy.state.objectives, ISSUER + 1, carrier, 2, 0.0)
	assert_eq(kept, [posting], "the same one, not a second")
	b5.system_threats.clear()
	CommanderReinforce.keep_posted(galaxy.state.objectives, ISSUER + 1, carrier, 2, 0.0)
	assert_eq(posting.state, Objective.State.CANCELLED)


func test_the_hunt_over_the_posting_ends_with_or_without_a_commander() -> void:
	# Else its open slots would draw the next pilots out to an empty system.
	_pilots(carrier, 2)
	_threats(3)
	var pilot := _flying(away, Vector3(0, 0, 10000))
	var runner := _hunter(pilot)
	var posting := CommanderReinforce.order_for(pilot, galaxy)
	b5.system_threats.clear()
	runner.tick(2)
	assert_eq(posting.state, Objective.State.CANCELLED)


func test_too_damaged_to_fight_it_goes_home_and_its_place_opens() -> void:
	b5.doctrine = FactionDoctrine.new()
	b5.doctrine.retreat_when_hull_percent = 0.5
	_pilots(carrier, 2)
	_threats(3)
	var pilot := _flying(away, Vector3(0, 0, 10000))
	var runner := _hunter(pilot)
	var posting := CommanderReinforce.order_for(pilot, galaxy)
	pilot.current_ship.health = int(pilot.current_ship.max_health * 0.2)
	runner.tick(2)
	assert_eq(_types_for(pilot), [Objective.Type.TRAVEL, Objective.Type.DOCK])
	assert_eq(posting.state, Objective.State.OPEN, "another may take its place")


func test_the_last_foothold_lost_those_sent_stay_to_fight() -> void:
	_pilots(carrier, 2)
	_threats(3)
	var posting := _post()[0]
	var pilot := _flying(away, Vector3(0, 0, 29000))
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, b5, galaxy.factions)
	sentinel.faction_id = raiders.faction_id
	_pilots(carrier, 2)
	_threat(900)
	posting.slots = 1
	assert_eq(_post(), [posting])
	assert_eq(posting.slots, 1, "but no more are sent")


func test_a_place_it_cannot_quite_reach_is_searched_from_close_by() -> void:
	# A hostile last seen beside a station: its hull keeps the pilot off.
	_pilots(carrier, 2)
	_threat(900)
	var pilot := _flying(away, Vector3(0, 0, 10000))
	var runner := _hunter(pilot)
	pilot.current_ship.place(Transform3D(Basis(), Vector3(0, 0, 31000.0 - HuntSearch.NEAR + 100.0)))
	runner.tick(3)
	assert_almost_eq(pilot.ai_pilot.current_target(), Vector3(0, 0, 31000), Vector3.ONE)
	NetworkTime._tick += int(HuntSearch.LOOK_SECONDS / NetworkTime.ticktime) + 2
	runner.tick(2)
	assert_almost_eq(pilot.ai_pilot.current_target().distance_to(Vector3(0, 0, 31000)), HuntSearch.RADIUS, 1.0)
