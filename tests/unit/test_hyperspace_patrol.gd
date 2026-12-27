extends GutTest
## NPC hyperspace travel, slice 5 (owner, 2026-12-14 and 2026-12-16): a
## commander keeps a hyperspace patrol posted, doctrine's hyperspace_patrol
## fighters (Babylon 5: a pair). Its pilots launch, leave by their system's
## gate, fly out along each tachyon beam from their own beacon (50 km, or short
## of the far beacon's 15 km) and back, turning 20 km out (not at the beacon,
## where coming back would open the home gate each time), then go home by the
## exit (TRAVEL) and land on their carrier (DOCK); the posting stays open, so
## they launch again. Beam braking is planned on the main engines (#22).

const Ticks := preload("res://tests/unit/ticks.gd")

const HOME_POINT := Vector3(10000, 2000, -5000)
const NORTH_POINT := HOME_POINT + Vector3(0, 0, -60000)  # Near: its leg stops 20 km short of it.
const EAST_POINT := HOME_POINT + Vector3(300000, 0, 0)  # Far: 50 km out.

var galaxy: Galaxy
var home: System
var hyperspace: System
var b5: Faction
var aircrew: Faction
var carrier: Ship
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	galaxy.state.world_seed = 1234
	var ea := galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	aircrew = galaxy.factions.create("Aircrew", true, false, b5)
	home = _system("Home", HOME_POINT)
	_system("North", NORTH_POINT)
	_system("East", EAST_POINT)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	NavBeacons.place_all(galaxy)
	carrier = Content.instantiate(&"b5:hyperion")
	carrier.ship_id = galaxy.ids.next_ship()
	carrier.name = "Carrier"
	carrier.is_capital = true
	home.add_ship(carrier)
	carrier.faction_id = b5.faction_id
	carrier.position = Vector3(0, 0, 30000)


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


func _doctrine(count: int) -> FactionDoctrine:
	var d := FactionDoctrine.new()
	d.hyperspace_patrol = count
	return d


## An NPC of the carrier's air group (Zeta Wing) at a Starfury's helm in
## [param zone] at [param at].
func _npc(zone: System, at: Vector3) -> Character:
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	fighter.name = "Patroller"
	fighter.faction_id = aircrew.faction_id
	zone.add_ship(fighter)
	fighter.place(Transform3D(Basis(), at))
	var pilot := fighter.spawn_crew(Character.pilot_data("Zeta 1", aircrew.faction_id, 1, galaxy.ids.next_pilot()))
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", pilot.pilot_id)
	assert_true((fighter.get_node("Consoles/Cockpit") as Console).occupy(pilot), "at the helm")
	return pilot


func _post(count: int) -> Objective:
	return HyperspacePatrol.keep_posted(galaxy.state.objectives, 77, carrier, count)


# The circuit ------------------------------------------------------------------

func test_the_circuit_goes_out_along_each_beam_and_turns_20_km_out() -> void:
	var legs := HyperspacePatrol.circuit(galaxy, "Home")
	assert_eq(legs.size(), 6, "per beam: to the turn, out, back to the turn")
	var outs := []
	for i in range(0, legs.size(), 3):
		var turn: Vector3 = legs[i]
		assert_almost_eq(turn.distance_to(HOME_POINT), HyperspacePatrol.TURN, 1.0, "turns 20 km out")
		assert_eq(legs[i + 2], turn, "back to the same turn")
		var out: Vector3 = legs[i + 1]
		var along := (out - HOME_POINT).normalized()
		assert_almost_eq(along.dot((turn - HOME_POINT).normalized()), 1.0, 1e-6, "out along the same beam")
		outs.append(snappedf(out.distance_to(HOME_POINT), 1.0))
	outs.sort()
	# North is 60 km off: out to 15 km (its exit's range) + 5 km short of it. East: the full 50 km.
	assert_eq(outs, [40000.0, 50000.0])


func test_no_circuit_without_a_beacon() -> void:
	assert_true(HyperspacePatrol.circuit(galaxy, "Nowhere").is_empty())
	assert_true(HyperspacePatrol.circuit(galaxy, "hyperspace").is_empty())


func test_a_leg_is_flown_until_within_a_kilometre() -> void:
	var legs := HyperspacePatrol.circuit(galaxy, "Home")
	assert_eq(HyperspacePatrol.leg_after(0, legs[0] + Vector3(0, 0, 5000), legs), 0, "not there yet")
	assert_eq(HyperspacePatrol.leg_after(0, legs[0] + Vector3(0, 900, 0), legs), 1, "there: the next")
	assert_eq(HyperspacePatrol.leg_after(5, legs[5], legs), 6, "the last: done (size)")


# The commander's posting --------------------------------------------------------

func test_doctrine_wants_no_hyperspace_patrol_by_default() -> void:
	assert_eq(FactionDoctrine.new().hyperspace_patrol, 0)


func test_the_commander_posts_one_hyperspace_patrol_with_doctrine_slots() -> void:
	var posting := _post(2)
	assert_not_null(posting)
	assert_eq(posting.type, Objective.Type.HYPERSPACE_PATROL)
	assert_eq(posting.audience, Objective.Audience.POSTED)
	assert_eq(posting.slots, 2)
	assert_eq(posting.params.get("anchor_ship_id"), carrier.ship_id)
	assert_eq(posting.params.get("system"), "Home")
	assert_eq(_post(2), posting, "kept, not posted again")
	assert_null(HyperspacePatrol.keep_posted(galaxy.state.objectives, 77, carrier, 0), "none wanted")
	assert_eq(posting.state, Objective.State.CANCELLED)


func test_no_posting_where_there_is_no_circuit() -> void:
	var lonely: System = preload("res://systems/system_template.tscn").instantiate()
	lonely.name = "Lonely"
	galaxy.zones.add_system(lonely)
	var ship: Ship = Content.instantiate(&"b5:hyperion")
	ship.ship_id = galaxy.ids.next_ship()
	lonely.add_ship(ship)
	ship.faction_id = b5.faction_id
	assert_null(HyperspacePatrol.keep_posted(galaxy.state.objectives, 77, ship, 2))


func test_the_commander_tree_keeps_the_hyperspace_patrol_posted() -> void:
	var tree: BehaviorTree = load("res://ai/roles/command.tres")
	var scripts := []
	for i in tree.root_task.get_child_count():
		scripts.append(tree.root_task.get_child(i).get_script())
	assert_has(scripts, preload("res://ai/tasks/command/post_hyperspace_patrol.gd"))


func test_babylon_5_keeps_a_pair_out_in_sandbox_and_testbox() -> void:
	for id in [&"b5:sandbox", &"b5:testbox"]:
		var scenario := load(Content.path_of(id)) as Scenario
		var found := false
		for f in scenario.factions:
			if f.name == "Babylon 5":
				found = true
				assert_eq(f.doctrine.hyperspace_patrol, 2, id)
		assert_true(found, id)


# Taking it -----------------------------------------------------------------------

func test_its_carriers_pilots_take_it_and_launch_for_it() -> void:
	var posting := _post(2)
	var pilot := _npc(home, Vector3(0, 0, 25000))
	assert_true(CrewOrders.can_do(pilot, posting), "a pilot of its air group flies for the carrier")
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, pilot.faction, galaxy.factions)
	assert_eq(HyperspacePatrol.order_for(pilot, galaxy), posting)
	assert_ne(CrewOrders.launch_for_orders(pilot, galaxy), "nothing to fly out for")


func test_the_pilot_tree_fights_then_travels_then_patrols_hyperspace_then_flies_orders() -> void:
	var tree: BehaviorTree = load("res://ai/roles/pilot.tres")
	var act: BTTask = tree.root_task.get_child(1)
	assert_eq(act.get_child_count(), 7)
	var patrol: BTTask = act.get_child(3)
	assert_true(patrol is BTDynamicSequence, "a fight still interrupts it")
	assert_eq(patrol.get_child(0).get_script(), preload("res://ai/tasks/hyperspace_patrol/has_hyperspace_patrol.gd"))
	assert_eq((patrol.get_child(1) as BTSubtree).subtree.resource_path, "res://ai/trees/hyperspace_patrol.tres")


func test_the_patrol_tree_rides_in_then_flies_the_circuit_else_leaves_by_the_gate() -> void:
	var tree: BehaviorTree = load("res://ai/trees/hyperspace_patrol.tres")
	var legs: BTTask = tree.root_task
	assert_true(legs is BTDynamicSelector, "re-picks the leg each tick")
	assert_eq(legs.get_child_count(), 3)
	assert_eq(legs.get_child(0).get_script(), preload("res://ai/tasks/travel/ride_in.gd"))
	var circuit: BTTask = legs.get_child(1)
	assert_eq(circuit.get_child(0).get_script(), preload("res://ai/tasks/travel/in_hyperspace.gd"))
	# Dynamic, so "is the circuit done" is asked again on every tick of a leg.
	var legs_or_home: BTTask = circuit.get_child(1)
	assert_true(legs_or_home is BTDynamicSelector)
	var finish: BTTask = legs_or_home.get_child(0)
	assert_eq(finish.get_child(0).get_script(), preload("res://ai/tasks/hyperspace_patrol/circuit_finished.gd"))
	assert_eq(finish.get_child(1).get_script(), preload("res://ai/tasks/hyperspace_patrol/send_patrol_home.gd"))
	assert_eq(legs_or_home.get_child(1).get_script(), preload("res://ai/tasks/hyperspace_patrol/fly_leg.gd"))
	var origin: BTTask = legs.get_child(2)
	assert_eq(origin.get_child(0).get_script(), preload("res://ai/tasks/travel/fly_to_gate_approach.gd"))
	assert_eq(origin.get_child(origin.get_child_count() - 1).get_script(),
			preload("res://ai/tasks/travel/enter_vortex.gd"))


# Flying it -------------------------------------------------------------------------

func test_in_hyperspace_it_follows_the_beam_to_its_first_turn() -> void:
	var posting := _post(2)
	var pilot := _npc(hyperspace, HOME_POINT + Vector3(0, 0, 6000))
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, pilot.faction, galaxy.factions)
	var first: Vector3 = HyperspacePatrol.circuit(galaxy, "Home")[0]
	var before := pilot.current_ship.global_position.distance_to(first)
	var tick := 1000
	for i in 20:  # 10 s: it thinks after 1 s, then turns before it thrusts.
		NetworkTime._tick = tick + i * 30
		await Ticks.run(30, tick + i * 30, 4)
	assert_true(pilot.ai_pilot.following_beam(), "on a beam")
	assert_lt(pilot.current_ship.global_position.distance_to(first), before - 100.0, "toward its first turn")


func test_done_it_goes_home_by_the_exit_and_lands_and_the_slot_reopens() -> void:
	var posting := _post(2)
	var pilot := _npc(hyperspace, HOME_POINT + Vector3(0, 0, 20000))
	var board := galaxy.state.objectives
	board.claim(posting.id, pilot.pilot_id, pilot.faction, galaxy.factions)
	HyperspacePatrol.send_home(galaxy, posting, pilot.pilot_id)
	assert_false(pilot.pilot_id in posting.claims, "its slot is open again")
	assert_false(posting.is_closed(), "the posting stays")
	var orders := board.assigned_to(pilot.pilot_id)
	var types := orders.map(func(o: Objective) -> Objective.Type: return o.type)
	assert_has(types, Objective.Type.TRAVEL)
	assert_has(types, Objective.Type.DOCK)
	for o in orders:
		if o.type == Objective.Type.TRAVEL:
			assert_eq(o.params.get("destination"), "Home")
		else:
			assert_eq(o.params.get("carrier_id"), carrier.ship_id)
	assert_eq(NpcTravel.order_for(pilot, galaxy).type, Objective.Type.TRAVEL, "travel first, then the dock")


func test_sent_home_from_its_last_turn_it_heads_for_the_beacon() -> void:
	# The Sandbox run (2026-12-16): the circuit's last leg left the pilot holding
	# on the beam at that turn, and FollowBeam, seeing it already on a beam,
	# never sent it on to the beacon. Both patrollers sat 20 km out for good.
	var posting := _post(2)
	var legs := HyperspacePatrol.circuit(galaxy, "Home")
	var pilot := _npc(hyperspace, legs[legs.size() - 1])
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, pilot.faction, galaxy.factions)
	pilot.ai_pilot.follow_beam(legs[legs.size() - 1], 0.0)  # As the circuit leaves it.
	HyperspacePatrol.send_home(galaxy, posting, pilot.pilot_id)
	var before := pilot.current_ship.global_position.distance_to(HOME_POINT)
	var tick := 1000
	for i in 20:
		NetworkTime._tick = tick + i * 30
		await Ticks.run(30, tick + i * 30, 4)
	assert_lt(pilot.current_ship.global_position.distance_to(HOME_POINT), before - 100.0, "on toward the beacon")


func test_stood_down_before_launching_a_pilot_just_lets_go() -> void:
	# Claimed aboard the carrier, not launched yet: no TRAVEL or DOCK, which
	# would sit assigned and pull it home the next time it launches.
	var posting := _post(2)
	var pilot := carrier.spawn_crew(Character.pilot_data("Zeta 2", aircrew.faction_id, 1, galaxy.ids.next_pilot()))
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", pilot.pilot_id)
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, pilot.faction, galaxy.factions)
	_post(0)
	assert_false(pilot.pilot_id in posting.claims)
	assert_eq(galaxy.state.objectives.assigned_to(pilot.pilot_id), [], "nothing assigned")


func test_with_no_circuit_left_it_goes_home() -> void:
	var posting := _post(2)
	var pilot := _npc(hyperspace, HOME_POINT + Vector3(0, 0, 30000))
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, pilot.faction, galaxy.factions)
	posting.params["system"] = "Nowhere"  # As if its beacon had gone.
	var tick := 1000
	for i in 20:  # The pilot tree waits 1 s (frames, 4 ticks each) before it thinks.
		NetworkTime._tick = tick + i * 30
		await Ticks.run(30, tick + i * 30, 4)
	assert_false(pilot.pilot_id in posting.claims, "let go")
	var types := galaxy.state.objectives.assigned_to(pilot.pilot_id).map(
			func(o: Objective) -> Objective.Type: return o.type)
	assert_has(types, Objective.Type.TRAVEL, "not left idle in hyperspace")


func test_a_patrol_stood_down_sends_its_pilots_home() -> void:
	var posting := _post(2)
	var pilot := _npc(hyperspace, HOME_POINT + Vector3(0, 0, 30000))
	galaxy.state.objectives.claim(posting.id, pilot.pilot_id, pilot.faction, galaxy.factions)
	_post(0)
	var types := galaxy.state.objectives.assigned_to(pilot.pilot_id).map(
			func(o: Objective) -> Objective.Type: return o.type)
	assert_has(types, Objective.Type.TRAVEL, "not left in hyperspace")
	assert_has(types, Objective.Type.DOCK)


# Braking (#22) -------------------------------------------------------------------

func test_beam_braking_is_planned_on_the_main_engines_after_a_turn() -> void:
	var a := {"forward": 37.5, "reverse": 14.2, "lateral": 10.0, "vertical": 10.0}
	assert_almost_eq(BeamFlight.brake_for(a), 37.5 * Steering.FLIP_BRAKE_SHARE, 1e-6, "flip and burn")
	var strong_reverse := {"forward": 20.0, "reverse": 20.0, "lateral": 10.0, "vertical": 10.0}
	assert_almost_eq(BeamFlight.brake_for(strong_reverse), 20.0 * Steering.BRAKE_MARGIN, 1e-6,
			"reverse thrust when that is better")
