extends GutTest
## AiPilot: how an NPC flies (server only). It works out helm throttles itself,
## as a pilot's controls would set them: fly to a point and hold there, or
## follow a route. NPC helms take their input from it, never from the server
## machine's own keyboard.

const Ticks := preload("res://tests/unit/ticks.gd")
const SystemScene := preload("res://systems/system_template.tscn")

var stepper: ZoneStepper

## Ticks per physics frame: flights take tens of seconds.
const FAST := 4


func before_each() -> void:
	stepper = ZoneStepper.new()
	add_child_autofree(stepper)


func _npc_fighter(at := Vector3.ZERO) -> Character:
	var system: System = SystemScene.instantiate()  # One zone each: no collisions.
	add_child_autofree(system)
	stepper.add_zone(system)
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	ship.global_position = at
	var pilot: Character = ship.get_node("CrewMultiplayerSpawner").spawn(Character.pilot_data("Alpha 1", 0, 1, 1))
	(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	return pilot


func _speed(pilot: Character) -> float:
	return pilot.current_ship.linear_velocity.length()


func test_thrust_capability_comes_from_the_ships_thrusters() -> void:
	var pilot := _npc_fighter()
	var a := Steering.accelerations(pilot.current_ship)
	assert_almost_eq(a.forward, 37.5, 0.5, "the Starfury's main engines")
	assert_almost_eq(a.reverse, 14.2, 0.5)
	assert_almost_eq(a.lateral, 4.2, 0.2)
	assert_almost_eq(a.vertical, 4.2, 0.2)


func test_an_npc_never_flies_from_the_servers_keyboard() -> void:
	# NPCs carry the server's peer ID, so their controls were the server
	# machine's own: on a host, the host's keys flew every NPC.
	var pilot := _npc_fighter()
	Input.action_press("forward_full_thrust")
	await Ticks.run(30, 0, FAST)
	Input.action_release("forward_full_thrust")
	assert_lt(_speed(pilot), 0.5, "no AI orders: hands off, not the keyboard's")


func test_flies_to_a_point_and_holds_there() -> void:
	var pilot := _npc_fighter()
	var target := Vector3(300, 100, 700)  # Behind it (it faces -Z) and off to the side.
	pilot.ai_pilot.fly_to(target)
	await Ticks.run(1500, 0, FAST)  # 25 s.
	var ship := pilot.current_ship
	assert_lt(ship.global_position.distance_to(target), AiPilot.HOLD_RADIUS * 2.0, "arrived")
	assert_lt(_speed(pilot), 3.0, "and stopped")
	await Ticks.run(300, 0, FAST)
	assert_lt(ship.global_position.distance_to(target), AiPilot.HOLD_RADIUS * 2.0, "holds there")


func test_follows_a_route_in_order() -> void:
	var pilot := _npc_fighter()
	var route: Array[Vector3] = [Vector3(0, 0, -700), Vector3(700, 0, -700), Vector3(700, 0, 0)]
	pilot.ai_pilot.follow(route, false)
	var reached: Array[int] = []
	for i in 120:  # Up to 60 s.
		await Ticks.run(30, 0, FAST)
		if reached.is_empty() or reached.back() != pilot.ai_pilot.waypoint_index:
			reached.append(pilot.ai_pilot.waypoint_index)
		if pilot.ai_pilot.is_done():
			break
	assert_eq(reached, [0, 1, 2], "each waypoint in turn")
	assert_true(pilot.ai_pilot.is_done(), "the route is flown")
	await Ticks.run(600, 0, FAST)
	assert_lt(pilot.current_ship.global_position.distance_to(route[2]), AiPilot.HOLD_RADIUS * 2.0,
			"and it holds at the end of a route that doesn't loop")


func test_a_looping_route_goes_round_again() -> void:
	var pilot := _npc_fighter()
	var route: Array[Vector3] = [Vector3(0, 0, -600), Vector3(0, 0, 0)]
	pilot.ai_pilot.follow(route, true)
	var laps := 0
	var last := 0
	for i in 160:
		await Ticks.run(30, 0, FAST)
		if pilot.ai_pilot.waypoint_index < last:
			laps += 1
		last = pilot.ai_pilot.waypoint_index
		if laps >= 1:
			break
	assert_eq(laps, 1, "back to the first waypoint")
	assert_false(pilot.ai_pilot.is_done(), "a loop is never done")


func test_route_points_can_follow_a_moving_anchor() -> void:
	# A patrol round a carrier is relative to it (PatrolRoute.from_anchor).
	var pilot := _npc_fighter()
	var anchor := Node3D.new()
	pilot.current_ship.get_parent().add_child(anchor)
	var route: Array[Vector3] = [Vector3(0, 0, -500)]
	pilot.ai_pilot.follow(route, false, anchor)
	anchor.global_position = Vector3(1000, 0, 0)
	assert_almost_eq(pilot.ai_pilot.current_target(), Vector3(1000, 0, -500), Vector3.ONE * 0.01)
	anchor.queue_free()
	await get_tree().process_frame
	assert_almost_eq(pilot.ai_pilot.current_target(), Vector3(1000, 0, -500), Vector3.ONE * 0.01,
			"where it last was, once the anchor is gone")


# Docking ---------------------------------------------------------------------

## An NPC fighter and a Hyperion in one zone, [param apart] metres apart.
func _fighter_and_carrier(apart: float, carrier_velocity := Vector3.ZERO) -> Array:
	var pilot := _npc_fighter()
	var system := System.find_for(pilot.current_ship)
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	system.add_ship(carrier)
	carrier.place(Transform3D(Basis(), Vector3(apart, 0, 0)))
	carrier.linear_velocity = carrier_velocity
	return [pilot, carrier]


func _docked(pilot_ship: Variant) -> bool:  # Untyped: it may have been freed.
	return not is_instance_valid(pilot_ship) or pilot_ship.is_queued_for_deletion()


func test_docks_at_a_carrier() -> void:
	var pair := _fighter_and_carrier(1500.0)
	var pilot: Character = pair[0]
	var carrier: Ship = pair[1]
	var fighter := pilot.current_ship
	var lane := carrier.deck.request_dock(fighter)  # Cleared first (deck control).
	assert_not_null(lane)
	pilot.ai_pilot.dock(carrier, fighter.global_position, lane)
	DockStages.lead(pilot)
	for i in 120:  # Up to 60 s.
		await Ticks.run(30, 0, FAST)
		if _docked(fighter):
			break
	assert_true(_docked(fighter), "it flew in and docked")
	assert_eq(carrier.get_crew().filter(func(c: Character) -> bool: return c.name == &"Alpha 1").size(), 1,
			"its pilot is aboard the carrier")


func test_docks_at_a_moving_carrier() -> void:
	# A carrier under way: the pilot matches its velocity (docking is checked
	# relative to the carrier).
	var pair := _fighter_and_carrier(1500.0, Vector3(0, 0, -40))
	var pilot: Character = pair[0]
	var carrier: Ship = pair[1]
	var fighter := pilot.current_ship
	var lane := carrier.deck.request_dock(fighter)  # Cleared first (deck control).
	assert_not_null(lane)
	pilot.ai_pilot.dock(carrier, fighter.global_position, lane)
	DockStages.lead(pilot)
	for i in 120:
		await Ticks.run(30, 0, FAST)
		if _docked(fighter):
			break
	assert_true(_docked(fighter), "docked while the carrier moved")


func test_holding_near_a_moving_anchor_moves_with_it() -> void:
	var pair := _fighter_and_carrier(800.0, Vector3(0, 0, -30))
	var pilot: Character = pair[0]
	var carrier: Ship = pair[1]
	var route: Array[Vector3] = [Vector3(0, 300, 0)]
	pilot.ai_pilot.follow(route, false, carrier)
	await Ticks.run(1800, 0, FAST)  # 30 s.
	var relative := pilot.current_ship.linear_velocity - carrier.linear_velocity
	assert_lt(relative.length(), 3.0, "keeping station with it")
	assert_lt(pilot.current_ship.global_position.distance_to(pilot.ai_pilot.current_target()),
			AiPilot.HOLD_RADIUS * 2.0)


func test_the_approach_is_on_the_pilots_side_of_the_bay() -> void:
	# The Hyperion's boxes open both ways (+X and -X): come in from where you are.
	var pair := _fighter_and_carrier(1500.0)
	var carrier: Ship = pair[1]
	var west := BayApproach.to(carrier, carrier.global_position + Vector3(-2000, 0, 0))
	var east := BayApproach.to(carrier, carrier.global_position + Vector3(2000, 0, 0))
	assert_lt(west[0].x, carrier.global_position.x, "from -X: the -X opening")
	assert_gt(east[0].x, carrier.global_position.x, "from +X: the +X opening")
	assert_almost_eq(west[0].distance_to(west[1]), 400.0, 1.0, "lined up with its own box")


func test_small_craft_use_babylon_5s_own_port() -> void:
	# Owner: the port under rotation is for sub-capital craft; the root one is
	# meant for capital ships (it takes small craft, but AI pilots don't aim for it).
	var pilot := _npc_fighter()
	var station: Ship = Content.instantiate(&"b5:babylon_5")
	System.find_for(pilot.current_ship).add_ship(station)
	var capital_port := station.get_node("Area3DDock/CollisionShape3D") as Node3D
	var near_capital_port := capital_port.global_position + Vector3(0, 0, -2000)
	var way := BayApproach.to(station, near_capital_port)
	var small_port := station.get_node("rotation/Main Docking Bay/CollisionShape3D") as Node3D
	assert_almost_eq(way[1], small_port.global_position, Vector3.ONE * 0.5, "into the sub-capital port")
	assert_lt(way[0].z, way[1].z, "from out ahead, on -Z")


func test_a_heavy_ship_beside_its_point_settles_on_it_without_circling() -> void:
	# Its side jets have a tenth of its engines' push. It planned its speed with the engines,
	# came past too fast to stop and circled for good, 500 m out (2026-12-24).
	var starts: Array[Vector3] = [Vector3(0, 200, 0), Vector3(0, -400, 0), Vector3(400, 0, 0),
			Vector3(0, 0, 400)]
	var pilots: Array[Character] = []
	for held: bool in [false, true]:  # Any heading, then one it must turn to, as at a gate.
		for start in starts:
			var system: System = SystemScene.instantiate()
			add_child_autofree(system)
			stepper.add_zone(system)
			var ship: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
			system.add_ship(ship)
			ship.place(Transform3D(Basis(), start))
			var pilot := ship.spawn_crew(Character.pilot_data("Hauler %d" % pilots.size(), 0, 0, 1 + pilots.size()))
			(ship.get_node("Consoles/ConsoleHelm") as Console).occupy(pilot)
			pilot.ai_pilot.fly_to(Vector3.ZERO)
			if held:
				pilot.ai_pilot.face(Vector3.RIGHT)
			pilots.append(pilot)
	var farthest: Array[float] = []
	farthest.resize(pilots.size())
	for i in 14:
		await Ticks.run(300, i * 300, 10)
		for k in pilots.size():
			if i >= 6:  # From 35 s on: past its point, if it goes past.
				farthest[k] = maxf(farthest[k], pilots[k].current_ship.global_position.length())
	for k in pilots.size():
		var at := "start %s%s" % [starts[k % starts.size()], ", nose held" if k >= starts.size() else ""]
		assert_lt(farthest[k], 300.0, "%s: no swinging out" % at)
		assert_lt(pilots[k].current_ship.global_position.length(), 60.0, "%s: there" % at)
		assert_lt(_speed(pilots[k]), 2.0, "%s: at rest" % at)


func test_ships_that_must_turn_to_stop_settle_on_their_point() -> void:
	# They burned while still turning, and left no time to turn about before braking: from
	# these starts a Hyperion circled 10 km out, for good (2026-12-24).
	var starts: Dictionary[StringName, Vector3] = {
		&"b5:hyperion": Vector3(0, 0, 3000),
		&"b5:raider_carrier": Vector3(0, -500, 0),
		&"b5:raider_fighter": Vector3(-400, 0, 0),
		&"b5:ea_freighter_medium": Vector3(-300, -900, 3000),
	}
	var pilots: Array[Character] = []
	for id in starts:
		var system: System = SystemScene.instantiate()
		add_child_autofree(system)
		stepper.add_zone(system)
		var ship: Ship = Content.instantiate(id)
		system.add_ship(ship)
		ship.place(Transform3D(Basis(), starts[id]))
		var pilot := ship.spawn_crew(Character.pilot_data("Helm %d" % pilots.size(), 0, 0, 1 + pilots.size()))
		for helm in ship.find_children("*", "HelmCapability", true, false):
			(helm.get_parent() as Console).occupy(pilot)
		assert_not_null(pilot.current_console, "%s: at the helm" % id)
		pilot.ai_pilot.fly_to(Vector3.ZERO)
		pilots.append(pilot)
	await Ticks.run(60 * 130, 0, 10)
	var farthest: Array[float] = [0.0, 0.0, 0.0, 0.0]
	for i in 6:  # And stay there.
		await Ticks.run(300, 60 * 130 + i * 300, 10)
		for k in pilots.size():
			farthest[k] = maxf(farthest[k], pilots[k].current_ship.global_position.length())
	for k in pilots.size():
		assert_lt(farthest[k], 110.0, "%s: holds its point" % starts.keys()[k])
		assert_lt(_speed(pilots[k]), 3.0, "%s: at rest" % starts.keys()[k])


func test_a_big_ship_holding_turns_to_face_the_way_it_is_told() -> void:
	# A Hyperion waited at a gate with its nose anywhere, and was still turning when the
	# vortex closed 30 s later (2026-12-24).
	var pilots: Array[Character] = []
	for id: StringName in [&"b5:hyperion", &"b5:raider_carrier"]:
		var system: System = SystemScene.instantiate()
		add_child_autofree(system)
		stepper.add_zone(system)
		var ship: Ship = Content.instantiate(id)
		system.add_ship(ship)
		ship.place(Transform3D(Basis(), Vector3(0, 0, 500)))
		var pilot := ship.spawn_crew(Character.pilot_data("Helm %d" % pilots.size(), 0, 0, 1 + pilots.size()))
		for helm in ship.find_children("*", "HelmCapability", true, false):
			(helm.get_parent() as Console).occupy(pilot)
		assert_not_null(pilot.current_console, "%s: at the helm" % id)
		pilot.ai_pilot.fly_to(Vector3.ZERO)
		pilot.ai_pilot.face(Vector3.BACK)  # Right about.
		assert_false(pilot.ai_pilot.is_facing(ship), "%s: not yet" % id)
		pilots.append(pilot)
	await Ticks.run(60 * 150, 0, 10)
	for pilot in pilots:
		var ship := pilot.current_ship
		assert_gt((-ship.global_basis.z).dot(Vector3.BACK), 0.985, "%s: faces it" % ship.name)
		assert_true(pilot.ai_pilot.is_facing(ship), "%s: and knows it" % ship.name)
		assert_lt(ship.global_position.length(), 100.0, "%s: still at its point" % ship.name)
		assert_lt(_speed(pilot), 3.0, "%s: at rest" % ship.name)


func test_a_ship_without_side_jets_comes_to_rest_and_faces_the_way_it_is_told() -> void:
	# A Raider fighter waited at a gate with its nose anywhere, then wove about as it turned
	# and burned, and missed the vortex. With a stronger main engine it swung round its
	# point for good, 60 to 100 m out: faster in than it could turn to stop (2026-12-24).
	var pilots: Array[Character] = []
	for push: float in [78453.2, 149061.08, 274586.2]:
		var system: System = SystemScene.instantiate()
		add_child_autofree(system)
		stepper.add_zone(system)
		var ship: Ship = Content.instantiate(&"b5:raider_fighter")
		for engine in ["Thruster", "Thruster2", "Thruster3", "Thruster4"]:
			ship.get_node("Engines/" + engine).max_force = push
		system.add_ship(ship)
		ship.place(Transform3D(Basis(), Vector3(-100, 60, 700)))
		ship.linear_velocity = Vector3(12, 15, -40)
		var pilot := ship.spawn_crew(Character.pilot_data("Helm %d" % pilots.size(), 0, 0, 1 + pilots.size()))
		for helm in ship.find_children("*", "HelmCapability", true, false):
			(helm.get_parent() as Console).occupy(pilot)
		assert_not_null(pilot.current_console, "%.0f N: at the helm" % push)
		pilot.ai_pilot.fly_to(Vector3.ZERO)
		pilot.ai_pilot.face(Vector3.RIGHT)
		pilots.append(pilot)
	await Ticks.run(60 * 100, 0, 10)
	var faced := [0, 0]
	for i in 10:
		await Ticks.run(120, 60 * 100 + i * 120, 10)
		for k in 2:
			var ship := pilots[k].current_ship
			assert_lt(ship.global_position.length(), 100.0, "engine %d: at its point" % k)
			if (-ship.global_basis.z).dot(Vector3.RIGHT) > 0.985 and _speed(pilots[k]) < 3.0:
				faced[k] += 1
	for k in 2:
		assert_true(pilots[k].ai_pilot.is_done(), "engine %d: arrived" % k)
		assert_gt(faced[k], 7, "engine %d: at rest, facing it, nearly all the time" % k)


func test_a_heavy_freighter_does_not_turn_side_on_as_it_brakes() -> void:
	# Done speeding up, it swung its nose round to the last of its sideways drift, had no
	# brakes for a while, and went past the gate's approach point by 2 km (2026-12-24).
	var system: System = SystemScene.instantiate()
	add_child_autofree(system)
	stepper.add_zone(system)
	var ship: Ship = Content.instantiate(&"b5:ea_freighter_medium")
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), Vector3(5500, 0, 300)))
	var pilot := ship.spawn_crew(Character.pilot_data("Hauler", 0, 0, 1))
	for helm in ship.find_children("*", "HelmCapability", true, false):
		(helm.get_parent() as Console).occupy(pilot)
	assert_not_null(pilot.current_console, "at the helm")
	pilot.ai_pilot.fly_to(Vector3.ZERO)
	pilot.ai_pilot.face(Vector3.LEFT)
	var past := 0.0
	for i in 26:
		await Ticks.run(300, i * 300, 10)
		past = maxf(past, -ship.global_position.x)
	assert_lt(past, 300.0, "hardly past it")
	assert_lt(ship.global_position.length(), 100.0, "at its point in 130 s")
	assert_lt(_speed(pilot), 3.0, "at rest")
