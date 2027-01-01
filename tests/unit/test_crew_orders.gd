extends GutTest
## Crew taking orders (server): an idle NPC scores the open objectives it can
## carry out and claims the best (utility); aboard a carrier with a patrol
## claimed it asks to launch, as a player would; at a fighter's helm it flies
## its patrol with its AI pilot. First pass: PATROL, for the pilots of the
## carrier's air group.

var galaxy: Galaxy
var system: System
var b5: Faction


## NetworkTime's tick before the test: FlyOrders moves it, and left moved it broke
## docking tests that ran later (they count ticks from 0).
var _saved_tick := 0


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	b5 = galaxy.factions.create("Babylon 5", false, false, ea)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)


func after_each() -> void:
	NetworkTime._tick = _saved_tick


func _carrier(x := 0.0) -> Ship:
	var hyperion: Ship = Content.instantiate(&"b5:hyperion")
	hyperion.ship_id = galaxy.ids.next_ship()
	system.add_ship(hyperion)
	hyperion.faction_id = b5.faction_id
	hyperion.position = Vector3(x, 0, 0)
	return hyperion


func _aboard(ship: Ship, pilot_name: String, faction: Faction) -> Character:
	return ship.spawn_crew(Character.pilot_data(pilot_name, faction.faction_id, 0, galaxy.ids.next_pilot()))


## A Babylon 5 pilot aboard [param carrier], in its air group's Alpha Wing.
func _pilot(carrier: Ship) -> Character:
	var pilot := _aboard(carrier, "Alpha 1", b5)
	galaxy.state.air_groups.add(carrier.ship_id, "Alpha Wing", pilot.pilot_id)
	return pilot


func _patrol(anchor: Ship, slots := 3) -> Objective:
	return CommanderPatrol.keep_patrol_posted(galaxy.state.objectives, 99, anchor, slots, 20000.0)


# Choosing ------------------------------------------------------------------

func test_a_pilot_of_the_carriers_air_group_can_patrol_round_it() -> void:
	# Carrier air groups (owner, 2026-12-14): a wing of the carrier that posted
	# the patrol. Factions stay political.
	var carrier := _carrier()
	var patrol := _patrol(carrier)
	var pilot := _aboard(carrier, "Warren Keffer", b5)
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", pilot.pilot_id)
	assert_true(CrewOrders.can_do(pilot, patrol))
	assert_false(CrewOrders.can_do(_aboard(carrier, "Ivanova", b5), patrol), "staff: in no air group")


func test_another_carriers_air_group_doesnt_patrol_round_this_one() -> void:
	var carrier := _carrier()
	var other := _carrier(5000)
	var patrol := _patrol(carrier)
	var pilot := _aboard(carrier, "Alpha 1", b5)
	galaxy.state.air_groups.add(other.ship_id, "Alpha Wing", pilot.pilot_id)
	assert_false(CrewOrders.can_do(pilot, patrol))


func test_a_pilot_of_the_carriers_air_group_follows_its_intercept() -> void:
	var carrier := _carrier()
	var pilot := _aboard(carrier, "Warren Keffer", b5)
	var staff := _aboard(carrier, "Ivanova", b5)
	galaxy.state.air_groups.add(carrier.ship_id, "Zeta Wing", pilot.pilot_id)
	var params := {"position": Vector3(1000, 0, 0), "contact_ship_id": 77,
			"anchor_ship_id": carrier.ship_id, "system": "epsilon"}
	var board := galaxy.state.objectives
	assert_true(CrewOrders.can_do(pilot, board.assign(Objective.Type.INTERCEPT, 99, pilot.pilot_id,
			b5.faction_id, params, "Intercept")))
	assert_false(CrewOrders.can_do(staff, board.post(Objective.Type.INTERCEPT, 99, b5.faction_id, 1,
			params, "Intercept")), "staff take no posted intercepts")


func test_an_order_given_outright_is_followed_by_a_pilot_in_no_air_group() -> void:
	# PvE's Raiders (owner, 2026-12-15): the WaveDirector orders the pilots it
	# made by name, with the target as the anchor, not their own carrier. An
	# order given outright counts whatever their air group; posted ones don't.
	var carrier := _carrier()
	var raider := _aboard(carrier, "Raider Pilot 1-1", b5)
	var params := {"position": Vector3(1000, 0, 0), "contact_ship_id": 77,
			"anchor_ship_id": 77, "system": "epsilon"}
	var board := galaxy.state.objectives
	assert_true(CrewOrders.can_do(raider, board.assign(Objective.Type.INTERCEPT, 0, raider.pilot_id,
			b5.faction_id, params, "Attack")), "an intercept given to them")
	assert_true(CrewOrders.can_do(raider, board.assign(Objective.Type.PATROL, 0, raider.pilot_id,
			b5.faction_id, {"anchor_ship_id": 77, "route": []}, "Patrol")), "a patrol given to them")
	assert_false(CrewOrders.can_do(raider, board.post(Objective.Type.INTERCEPT, 0, b5.faction_id, 1,
			params, "Intercept")), "a posted one is for the anchor's air group")
	var other := _aboard(carrier, "Ivanova", b5)
	assert_false(CrewOrders.can_do(other, board.assign(Objective.Type.INTERCEPT, 0, raider.pilot_id,
			b5.faction_id, params, "Attack")), "given to someone else")


func test_utility_prefers_the_nearer_patrol() -> void:
	# Patrols given outright, so both carriers' count for this pilot.
	var here := _carrier(0)
	var far := _carrier(40000)
	var pilot := _aboard(here, "Alpha 1", b5)
	var board := galaxy.state.objectives
	var near_patrol := board.assign(Objective.Type.PATROL, 99, pilot.pilot_id, b5.faction_id,
			{"anchor_ship_id": here.ship_id, "system": "epsilon", "route": []}, "Patrol")
	var far_patrol := board.assign(Objective.Type.PATROL, 99, pilot.pilot_id, b5.faction_id,
			{"anchor_ship_id": far.ship_id, "system": "epsilon", "route": []}, "Patrol")
	assert_gt(CrewOrders.score(pilot, near_patrol, galaxy), CrewOrders.score(pilot, far_patrol, galaxy))
	assert_eq(TakeOrders.claim(pilot, galaxy), near_patrol)
	assert_has(near_patrol.claims, pilot.pilot_id)


func test_a_pilot_holds_one_claim_at_a_time() -> void:
	var carrier := _carrier()
	var first := _patrol(carrier)
	var pilot := _pilot(carrier)
	assert_eq(TakeOrders.claim(pilot, galaxy), first)
	assert_eq(TakeOrders.claim(pilot, galaxy), first, "keeps what it has")
	assert_eq(first.claims.size(), 1)


func test_nothing_to_claim_for_staff() -> void:
	var carrier := _carrier()
	_patrol(carrier)
	assert_null(TakeOrders.claim(_aboard(carrier, "Ivanova", b5), galaxy))


func test_the_take_orders_tree_tries_break_off_then_keep_then_a_new_order() -> void:
	var tree: BehaviorTree = load(TakeOrders.TREE)
	var root: BTTask = tree.root_task
	assert_true(root is BTSelector)
	assert_eq(root.get_child_count(), 4)
	assert_eq(root.get_child(0).get_script(), preload("res://ai/tasks/crew/break_off_for_intercept.gd"))
	assert_eq(root.get_child(1).get_script(), preload("res://ai/tasks/wing/take_wing_mission.gd"),
			"before keeping a claim: a wing commander leaves its patrol for one")
	assert_eq(root.get_child(2).get_script(), preload("res://ai/tasks/crew/holds_claim.gd"))
	var fresh: BTTask = root.get_child(3)
	assert_true(fresh is BTSequence)
	assert_true(fresh.get_child(0) is BTInvert, "a console order blocks taking a posting")
	assert_eq(fresh.get_child(0).get_child(0).get_script(), preload("res://ai/tasks/crew/has_console_order.gd"))
	assert_eq(fresh.get_child(1).get_child(0).get_script(), preload("res://ai/tasks/crew/claim_assigned.gd"),
			"an order given to it comes before anything posted")
	assert_eq(fresh.get_child(1).get_child(1).get_script(), preload("res://ai/tasks/crew/claim_best_posted.gd"))


func test_claim_objective_looks_again_only_every_so_many_ticks_while_it_holds_a_claim() -> void:
	b5.doctrine = FactionDoctrine.new()
	b5.doctrine.intercept_range = 20000.0
	var carrier := _carrier()
	var patrol := _patrol(carrier)
	var pilot := _pilot(carrier)
	var claim := preload("res://ai/tasks/crew/claim_objective.gd").new()
	claim.think_ticks = 60
	var subtree := BTSubtree.new()
	subtree.subtree = load(TakeOrders.TREE)
	subtree.blackboard_plan = BlackboardPlan.new()
	claim.add_child(subtree)
	var tree := BehaviorTree.new()
	tree.root_task = claim
	var runner := TreeRunner.of(tree, pilot)
	NetworkTime._tick = 100
	assert_eq(runner.tick(), BT.SUCCESS, "holding none, it thinks and claims")
	assert_has(patrol.claims, pilot.pilot_id)
	b5.contact_memory[500] = {"seen": 0.0, "position": Vector3(8000, 0, 0), "system": "epsilon"}
	var intercept := CommanderIntercept.keep_intercepts_posted(galaxy.state.objectives, 99, carrier, 2, 20000.0)[0]
	NetworkTime._tick = 101
	assert_eq(runner.tick(), BT.SUCCESS)
	assert_eq(CrewOrders.held_claim(pilot, galaxy), patrol, "between thoughts it keeps its patrol")
	NetworkTime._tick = 160
	assert_eq(runner.tick(), BT.SUCCESS)
	assert_eq(CrewOrders.held_claim(pilot, galaxy), intercept, "60 ticks on it breaks off for it")


func test_the_fly_orders_tree_has_a_branch_for_each_order_it_flies() -> void:
	var tree: BehaviorTree = load(FlyOrders.TREE)
	var root: BTTask = tree.root_task
	assert_true(root is BTDynamicSelector)
	assert_eq(root.get_child_count(), 8)
	var types := []
	for i in root.get_child_count():
		var branch: BTTask = root.get_child(i)
		assert_true(branch is BTDynamicSequence, "a branch ends when its order is no longer held")
		types.append(branch.get_child(0).type)
	assert_eq(types, [Objective.Type.INTERCEPT, Objective.Type.DOCK, Objective.Type.PATROL, Objective.Type.CARGO_RUN,
			Objective.Type.ESCORT, Objective.Type.RAID, Objective.Type.SCOUT, Objective.Type.LED_WING])
	var dock_order: BTTask = (root.get_child(1).get_child(1) as BTSubtree).subtree.root_task
	assert_eq(dock_order.get_script(), preload("res://ai/tasks/crew/dock_order.gd"), "it gives its place up on leaving")


func test_a_pilot_who_stops_homing_gives_up_its_clearance() -> void:
	var carrier := _carrier()
	var seated := _recalled_fighter(carrier)
	var order := TakeOrders.claim(seated, galaxy)
	assert_true(FlyOrders.fly(seated))
	var ship := seated.current_ship
	assert_not_null(carrier.deck.cleared_lane(ship))
	galaxy.state.objectives.cancel(order.id)  # Called off (or done): nothing held.
	assert_false(FlyOrders.fly(seated), "no order to fly")
	assert_null(carrier.deck.cleared_lane(ship), "the bay is free for the next")


func test_utility_scores_from_curves() -> void:
	var near := UtilityConsideration.new()
	near.input = &"distance"
	near.curve = UtilityConsideration.falling(0.2)  # 1 at 0, 0.2 at the far end.
	assert_almost_eq(UtilityScorer.score([near], {"distance": 0.0}), 1.0, 0.01)
	assert_almost_eq(UtilityScorer.score([near], {"distance": 1.0}), 0.2, 0.01)
	assert_almost_eq(UtilityScorer.score([near], {"distance": 4.0}), 0.2, 0.01, "inputs clamp to 0..1")
	var weak := UtilityConsideration.new()
	weak.input = &"distance"
	weak.curve = UtilityConsideration.falling(0.0)
	weak.weight = 0.5
	assert_almost_eq(UtilityScorer.score([weak], {"distance": 1.0}), 0.5, 0.01, "a weight softens it")
	assert_almost_eq(UtilityScorer.score([near, near], {"distance": 1.0}), 0.04, 0.01, "multiplied")


# Launching -----------------------------------------------------------------

func test_an_npc_launches_like_a_player() -> void:
	var carrier := _carrier()
	var pilot := _pilot(carrier)
	var staff := _aboard(carrier, "Ivanova", b5)
	var pilot_id := pilot.pilot_id
	assert_eq(ShipLaunch.launch(carrier, pilot, galaxy.ids), "")
	assert_true(pilot.is_queued_for_deletion(), "the passenger leaves the carrier")
	assert_has(carrier.get_crew(), staff, "the right passenger: not anyone with player ID 0")
	var fighters := system.get_ships().filter(func(s: Ship) -> bool: return s != carrier)
	assert_eq(fighters.size(), 1)
	var seated: Character = fighters[0].get_crew()[0]
	assert_eq(seated.pilot_id, pilot_id, "the same pilot, at the fighter's controls")
	assert_not_null(seated.current_console)


func test_a_claimed_patrol_launches_the_pilot() -> void:
	var carrier := _carrier()
	_patrol(carrier)
	var pilot := _pilot(carrier)
	TakeOrders.claim(pilot, galaxy)
	assert_eq(CrewOrders.launch_for_orders(pilot, galaxy), "")
	assert_eq(system.get_ships().size(), 2, "a fighter is out")


func test_no_launch_without_orders() -> void:
	var carrier := _carrier()
	var pilot := _pilot(carrier)
	assert_ne(CrewOrders.launch_for_orders(pilot, galaxy), "")
	assert_eq(system.get_ships().size(), 1)


# Flying --------------------------------------------------------------------

func test_a_pilot_flies_its_patrol_round_the_anchor() -> void:
	var carrier := _carrier()
	var patrol := _patrol(carrier)
	var pilot := _pilot(carrier)
	TakeOrders.claim(pilot, galaxy)
	ShipLaunch.launch(carrier, pilot, galaxy.ids)
	var fighter: Ship = system.get_ships().filter(func(s: Ship) -> bool: return s != carrier)[0]
	var seated: Character = fighter.get_crew()[0]
	assert_true(FlyOrders.fly(seated))
	assert_true(seated.ai_pilot.has_orders())
	var first: Vector3 = PatrolRoute.from_anchor(carrier, patrol.params.route)[0]
	assert_almost_eq(seated.ai_pilot.current_target(), first, Vector3.ONE * 0.01, "the route, round the carrier")


func test_pve_launches_three_of_babylon_5s_air_group_on_patrol() -> void:
	# The whole first pass, without ticks: Babylon 5's commander posts a patrol
	# of 3; three pilots of its air group (PvE's four wings, owner 2026-12-15)
	# claim it, launch and take their fighters' helms with orders; the station's
	# own staff stay aboard. Its first wave is 30 s away.
	var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
	world.scenario_id = &"b5:pve"
	add_child_autofree(world)
	assert_true(world.start_new_world())
	for i in 20:
		await wait_physics_frames(30)  # The crew think once a second.
		if _patrol_fighters(world).size() >= 3:
			break
	var fighters := _patrol_fighters(world)
	assert_eq(fighters.size(), 3, "three fighters out")
	_let_off_their_arms(fighters)
	# Each new pilot's tree thinks a second after taking the helm.
	for i in 6:
		await wait_physics_frames(30)
		if fighters.all(func(f: Ship) -> bool: return f.get_crew()[0].ai_pilot.has_orders()):
			break
	var postings := world.state.objectives.issued_by(_commander_id(world))
	assert_eq(postings.size(), 1)
	if postings.size() == 1:
		assert_eq(postings[0].state, Objective.State.FILLED)
	var b5_id: int = _ship_named(world, &"Babylon 5").ship_id
	for fighter in fighters:
		var pilot: Character = fighter.get_crew()[0]
		assert_eq(world.state.air_groups.carrier_of(pilot.pilot_id), b5_id,
				"%s is in Babylon 5's air group" % pilot.name)
		assert_eq(pilot.faction.resource_name, "Babylon 5", "%s: no wing faction" % pilot.name)
		assert_true(pilot.ai_pilot.has_orders(), "%s is flying the patrol" % pilot.name)
	var b5_ship: Ship = world.zones.systems()[0].get_ships().filter(
			func(s: Ship) -> bool: return s.name == &"Babylon 5")[0]
	var staff := b5_ship.get_crew().filter(func(c: Character) -> bool: return not c.is_queued_for_deletion())
	assert_eq(staff.size(), 7, "the commander, David Corwin and five wing pilots stay aboard")
	var deck := b5_ship.get_node("Consoles/DeckControl") as Console
	assert_eq(deck.occupant.name if deck.occupant else &"", &"David Corwin", "at deck control")


func test_sandbox_launches_babylon_5s_air_group_on_patrol() -> void:
	# The whole chain with an air group: Babylon 5's commander posts a patrol of
	# 2 (neutral space, by a gate) and a hyperspace patrol of 2 (slice 5), and four pilots of its four wings
	# (in Babylon 5's faction) claim them, launch and fly them; the rest stay aboard,
	# but for those flying its shuttles to other systems (#63 slice 3): one at once, more later.
	var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
	world.scenario_id = &"b5:sandbox"
	add_child_autofree(world)
	assert_true(world.start_new_world())
	var b5_ship := _ship_named(world, &"Babylon 5")
	var ran := System.find_for(b5_ship)
	var in_shuttle := func(f: Ship) -> bool: return String(f.name).begins_with("EA Shuttle")
	var in_fighter := func(f: Ship) -> bool: return not in_shuttle.call(f)
	for i in 20:
		await wait_physics_frames(30)  # The crew think once a second.
		if _patrol_fighters(world, ran).filter(in_fighter).size() >= 4:
			break
	var fighters := _patrol_fighters(world, ran).filter(in_fighter)
	assert_eq(fighters.size(), 4, "four fighters out")
	var kinds := fighters.map(func(f: Ship) -> Objective.Type:
			return world.state.objectives.claimed_by(f.get_crew()[0].pilot_id)[0].type)
	assert_eq(kinds.count(Objective.Type.PATROL), 2, "two on patrol")
	assert_eq(kinds.count(Objective.Type.HYPERSPACE_PATROL), 2, "a pair for hyperspace")
	_let_off_their_arms(fighters)
	for i in 6:
		await wait_physics_frames(30)
		if fighters.all(func(f: Ship) -> bool: return f.get_crew()[0].ai_pilot.has_orders()):
			break
	var groups := world.state.air_groups
	assert_eq(groups.wings(b5_ship.ship_id),
			PackedStringArray(["Alpha Wing", "Beta Wing", "Delta Wing", "Zeta Wing", "B5 Cargo Flight"]))
	for fighter in fighters:
		var pilot: Character = fighter.get_crew()[0]
		# By ID: node names can't hold "." (Susan B. Anntonny's reads "Susan B_").
		assert_eq(groups.carrier_of(pilot.pilot_id), b5_ship.ship_id,
				"%s is in Babylon 5's air group" % pilot.name)
		assert_true(pilot.ai_pilot.has_orders(), "%s is flying the patrol" % pilot.name)
	var staff := b5_ship.get_crew().filter(func(c: Character) -> bool: return not c.is_queued_for_deletion())
	var shuttles := _patrol_fighters(world, ran).filter(in_shuttle).size()
	assert_gt(shuttles, 0, "a cargo shuttle")
	assert_eq(staff.size() + shuttles, 16,
			"its other 5 pilots, 3 for the shuttles, David Corwin and seven named officers and guests")


func _ship_named(world: Galaxy, ship_name: StringName) -> Ship:
	for system in world.zones.systems():
		for s in system.get_ships():
			if s.name == ship_name:
				return s
	return null


func _patrol_fighters(world: Galaxy, system: System = null) -> Array:
	var out := []
	for s in (system if system else world.zones.systems()[0]).get_ships():
		if not s.is_station and not s.is_capital and not s.get_crew().is_empty():
			out.append(s)
	return out


## These worlds run no ticks, so nothing lets [param fighters] off Babylon 5's launch arms, and
## their pilots turn for their orders only once clear of them (ClearStationBay).
func _let_off_their_arms(fighters: Array) -> void:
	for f: Ship in fighters:
		f.freeze = false
		f.left_arm_of = 0


func _commander_id(world: Galaxy) -> int:
	for s in world.zones.systems()[0].get_ships():
		for c in s.get_crew():
			if c.current_console and c.current_console.get_capability(CommandCapability):
				return c.pilot_id
	return -1


# Going home ----------------------------------------------------------------

func _recalled_fighter(carrier: Ship) -> Character:
	var pilot := _pilot(carrier)
	_patrol(carrier)
	TakeOrders.claim(pilot, galaxy)
	ShipLaunch.launch(carrier, pilot, galaxy.ids)
	var fighter: Ship = system.get_ships().filter(func(s: Ship) -> bool: return s != carrier)[0]
	var seated: Character = fighter.get_crew()[0]
	# The commander sends it home (CommanderPatrol does this when fewer are wanted).
	var board := galaxy.state.objectives
	board.release_all(seated.pilot_id)
	board.assign(Objective.Type.DOCK, 99, seated.pilot_id, b5.faction_id,
			{"carrier_id": carrier.ship_id, "system": "epsilon"}, "Return to %s" % carrier.name)
	return seated


func test_a_recalled_pilot_takes_its_dock_order_and_flies_home() -> void:
	var carrier := _carrier()
	var seated := _recalled_fighter(carrier)
	var order := TakeOrders.claim(seated, galaxy)
	assert_not_null(order)
	assert_eq(order.type, Objective.Type.DOCK, "an order beats any posting")
	assert_true(FlyOrders.fly(seated))
	var lane := carrier.deck.cleared_lane(seated.current_ship)
	assert_not_null(lane, "cleared (deck control)")
	var way := BayApproach.to(carrier, seated.current_ship.global_position, lane)
	assert_almost_eq(seated.ai_pilot.current_target(), way[0], Vector3.ONE * 0.5, "to its bay's approach first")


func test_a_slow_ship_on_its_way_in_keeps_its_bay_a_while_longer() -> void:
	# A cargo shuttle's clearance lapsed 160 m short of the bay, every time (2026-12-23).
	var carrier := _carrier()
	var seated := _recalled_fighter(carrier)
	TakeOrders.claim(seated, galaxy)
	assert_true(FlyOrders.fly(seated))
	var late := DeckControl.CLEARANCE_TICKS - 10
	carrier.deck.update(late)
	assert_true(FlyOrders.fly(seated), "still lining up: not renewed yet")
	var ship := seated.current_ship
	ship.place(Transform3D(Basis(), seated.ai_pilot.current_target()))  # At the approach point,
	ship.linear_velocity = carrier.motion_velocity()  # stopped.
	assert_true(FlyOrders.fly(seated))
	carrier.deck.update(late + 100)
	assert_not_null(carrier.deck.cleared_lane(seated.current_ship), "renewed as it goes in")
	assert_true(FlyOrders.fly(seated))
	carrier.deck.update(late + DeckControl.CLEARANCE_TICKS + 10)
	assert_null(carrier.deck.cleared_lane(seated.current_ship), "but once: a stuck ship loses the bay")


func test_a_recalled_pilot_holds_off_until_cleared() -> void:
	# Deck control (2026-11-30): every bay held, it waits beside an approach point.
	var carrier := _carrier()
	var seated := _recalled_fighter(carrier)
	var others: Array[Ship] = []
	while true:  # Every bay held (the one it launched from is busy too).
		var other: Ship = Content.instantiate(&"b5:aurora_starfury")
		system.add_ship(other)
		other.faction_id = b5.faction_id
		if carrier.deck.request_dock(other) == null:
			carrier.deck.release(other)
			break
		others.append(other)
	TakeOrders.claim(seated, galaxy)
	assert_true(FlyOrders.fly(seated))
	assert_eq(carrier.deck.place_in_queue(seated.current_ship), 1, "waiting")
	var way := BayApproach.to(carrier, seated.current_ship.global_position)
	assert_almost_eq(seated.ai_pilot.current_target().distance_to(way[0]), 250.0, 0.5, "beside the approach point")
	assert_null(seated.ai_pilot.docking(), "holding, not going in")
	var freed := carrier.deck.cleared_lane(others[0])
	others[0].queue_free()
	await wait_physics_frames(1)
	carrier.deck.update(30)
	assert_true(FlyOrders.fly(seated), "asks again")
	assert_eq(carrier.deck.cleared_lane(seated.current_ship), freed)
	assert_not_null(seated.ai_pilot.docking(), "in it goes")


func test_waiting_pilots_hold_apart_and_off_the_way_in() -> void:
	# They once all held at the approach point itself: a cleared ship flew into
	# them, tumbled and lost its clearance (found 2026-12-13).
	var carrier := _carrier()
	var bays := carrier.deck.lanes().size()
	var ships: Array[Ship] = []
	for i in bays + 10:
		var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
		system.add_ship(ship)
		ship.faction_id = b5.faction_id
		carrier.deck.request_dock(ship)
		ships.append(ship)
	var from := Vector3(3000, 0, 0)
	var way := BayApproach.to(carrier, from)
	var spots: Array[Vector3] = []
	var waiting := ships.filter(func(s: Ship) -> bool: return carrier.deck.place_in_queue(s) > 0)
	assert_gt(waiting.size(), 8, "more than one ring of them")
	for ship: Ship in waiting:
		var pilot := AiPilot.new()
		pilot.hold_off(carrier, from, carrier.deck.hold_slot(ship))
		var spot := pilot.current_target()
		var nearest := Geometry3D.get_closest_point_to_segment_uncapped(spot, way[0], way[1])
		assert_gt(spot.distance_to(nearest), 200.0, "off the way in")
		for other in spots:
			assert_gt(spot.distance_to(other), 90.0, "apart")
		spots.append(spot)
	# One goes: the rest keep their spots, and the next to come takes the free one.
	var kept := carrier.deck.hold_slot(waiting[3])
	var freed := carrier.deck.hold_slot(waiting[1])
	carrier.deck.release(waiting[1])
	assert_eq(carrier.deck.hold_slot(waiting[3]), kept)
	carrier.deck.request_dock(waiting[1])
	assert_eq(carrier.deck.hold_slot(waiting[1]), freed)


func test_a_bay_is_not_held_for_a_far_ship_while_a_near_one_waits() -> void:
	# A ship 25 km out held Babylon 5's only bay for 2 minutes (2026-12-13).
	var carrier := _carrier()
	var deck := carrier.deck
	var holders: Array[Ship] = []
	for i in deck.lanes().size() + 3:  # The last three wait, in this order.
		var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
		system.add_ship(ship)
		ship.faction_id = b5.faction_id
		ship.place(Transform3D(Basis(), carrier.global_position + Vector3(0, 2000.0 + 100.0 * i, 0)))
		deck.request_dock(ship)
		holders.append(ship)
	var far: Ship = holders[-3]
	var near: Ship = holders[-2]
	var later: Ship = holders[-1]
	far.place(Transform3D(Basis(), carrier.global_position + Vector3(0, 25000, 0)))
	assert_eq(deck.place_in_queue(far), 1)
	deck.release(holders[0])
	deck.update(30)
	assert_not_null(deck.cleared_lane(near), "the first one near enough")
	assert_null(deck.cleared_lane(later))
	assert_eq(deck.place_in_queue(far), 1, "keeps its place")
	deck.release(later)
	deck.release(holders[1])
	deck.update(60)
	assert_not_null(deck.cleared_lane(far), "nobody nearer waits: cleared from afar")


func test_a_pilot_whose_clearance_lapsed_asks_again() -> void:
	var carrier := _carrier()
	var seated := _recalled_fighter(carrier)
	TakeOrders.claim(seated, galaxy)
	assert_true(FlyOrders.fly(seated))
	var ship := seated.current_ship
	assert_not_null(carrier.deck.cleared_lane(ship))
	carrier.deck.release(ship)  # As a lapse leaves it: no clearance, not queued.
	assert_true(FlyOrders.fly(seated))
	assert_true(carrier.deck.cleared_lane(ship) != null or carrier.deck.place_in_queue(ship) > 0,
			"cleared again, or waiting for it")


func test_a_pilot_whose_bay_goes_to_a_nearer_ship_holds_off_then_goes_in() -> void:
	var carrier := _carrier()
	var deck := carrier.deck
	var seated := _recalled_fighter(carrier)
	var ship := seated.current_ship
	ship.place(Transform3D(Basis(), carrier.global_position + Vector3(0, 25000, 0)))
	TakeOrders.claim(seated, galaxy)
	assert_true(FlyOrders.fly(seated))
	assert_not_null(deck.cleared_lane(ship), "nobody nearer waits")
	assert_not_null(seated.ai_pilot.docking())
	var near: Ship = null
	for i in deck.lanes().size() + 1:  # Until one of them takes its bay.
		near = Content.instantiate(&"b5:aurora_starfury")
		system.add_ship(near)
		near.faction_id = b5.faction_id
		near.place(Transform3D(Basis(), carrier.global_position + Vector3(0, 2000.0 + 100.0 * i, 0)))
		deck.request_dock(near)
		if deck.cleared_lane(ship) == null:
			break
	assert_null(deck.cleared_lane(ship))
	assert_true(FlyOrders.fly(seated))
	assert_null(seated.ai_pilot.docking(), "no longer going in")
	assert_true(seated.ai_pilot.has_orders(), "but on its way to wait there")
	assert_eq(deck.place_in_queue(ship), 1)
	ship.place(Transform3D(Basis(), carrier.global_position + Vector3(0, 5000, 0)))
	deck.release(near)
	deck.update(30)
	assert_true(FlyOrders.fly(seated))
	assert_not_null(deck.cleared_lane(ship))
	assert_not_null(seated.ai_pilot.docking(), "in it goes")


func test_docking_completes_the_order() -> void:
	var carrier := _carrier()
	var seated := _recalled_fighter(carrier)
	var order := TakeOrders.claim(seated, galaxy)
	var fighter := seated.current_ship
	fighter.is_spawning = false  # Clear of the bay (a launch takes 2 s).
	fighter.linear_velocity = carrier.linear_velocity
	assert_eq(DockingPolicy.try_dock(carrier, fighter), "")
	assert_eq(order.state, Objective.State.COMPLETED, "home")
	assert_eq(galaxy.state.objectives.claimed_by(seated.pilot_id), [])


func test_the_pve_commander_recalls_when_it_wants_fewer() -> void:
	var world: Galaxy = preload("res://Galaxy.tscn").instantiate()
	world.scenario_id = &"b5:pve"
	add_child_autofree(world)
	assert_true(world.start_new_world())
	for i in 20:
		await wait_physics_frames(30)
		_let_off_their_arms(_patrol_fighters(world))
		if _patrol_fighters(world).size() >= 3 and _patrol_fighters(world).all(
				func(f: Ship) -> bool: return f.get_crew()[0].ai_pilot.has_orders()):
			break
	assert_eq(_patrol_fighters(world).size(), 3, "three out on patrol")
	var patrols := world.factions.find_by_name("Babylon 5").doctrine.station_patrols
	patrols.neutral_system_by_gate = 1
	patrols.under_threat = 1
	var homeward := []
	for i in 10:
		await wait_physics_frames(30)  # The commander thinks once a second, the pilots too.
		homeward = _patrol_fighters(world).filter(func(f: Ship) -> bool:
				var held := world.state.objectives.claimed_by(f.get_crew()[0].pilot_id)
				return not held.is_empty() and held[0].type == Objective.Type.DOCK)
		if homeward.size() >= 2:
			break
	assert_eq(homeward.size(), 2, "two ordered home, and taking the order")
	for f: Ship in homeward:
		assert_true(f.get_crew()[0].ai_pilot.has_orders(), "flying home")


func test_docking_goes_by_stages_and_starts_again_after_a_break() -> void:
	# To the approach point, stop there, go in (#86): the tree says when. A fight, or a
	# lapsed clearance, in the middle: from the approach point again.
	var carrier := _carrier()
	var seated := _recalled_fighter(carrier)
	TakeOrders.claim(seated, galaxy)
	assert_true(FlyOrders.fly(seated))
	assert_eq(seated.ai_pilot.docking().stage, BayDocking.Stage.APPROACH)
	var ship := seated.current_ship
	ship.place(Transform3D(Basis(), seated.ai_pilot.current_target()))
	ship.linear_velocity = carrier.motion_velocity() + Vector3(0, 0, 20)
	assert_true(FlyOrders.fly(seated))
	assert_eq(seated.ai_pilot.docking().stage, BayDocking.Stage.STOP, "there, but too fast to go in")
	ship.linear_velocity = carrier.motion_velocity()
	assert_true(FlyOrders.fly(seated))
	assert_eq(seated.ai_pilot.docking().stage, BayDocking.Stage.IN)
	(seated.get_meta(&"fly_orders_runner") as TreeRunner).abort()  # As a fight does.
	ship.place(Transform3D(Basis(), ship.global_position + Vector3(0, 0, 400)))
	assert_true(FlyOrders.fly(seated))
	assert_eq(seated.ai_pilot.docking().stage, BayDocking.Stage.APPROACH, "from the start again")
