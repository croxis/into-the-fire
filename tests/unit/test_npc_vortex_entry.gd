extends GutTest
## NPC hyperspace travel, slice 2 (owner-approved plan, 2026-12-14): a pilot
## goes into an open gate vortex's yellow mouth without touching its walls or
## rim (AiPilot.thread_vortex, guarded by VortexApproach.predict), from wherever
## it starts; its entry ride then takes it to hyperspace. On a TRAVEL order the
## travel tree does that after the vortex opens (EnterVortex), and keeps out of
## a vortex that closes before it is in.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System
var hyperspace: System
var gate: SpaceObject
var drive: JumpDrive
var b5: Faction
var _saved_tick := 0
var _lost := []  # Ships destroyed during the test.


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_lost.clear()
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	b5 = galaxy.factions.create("Babylon 5")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Origin"
	galaxy.zones.add_system(system)
	var elsewhere: System = preload("res://systems/system_template.tscn").instantiate()
	elsewhere.name = "Elsewhere"
	galaxy.zones.add_system(elsewhere)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	gate = Content.instantiate(&"b5:jump_gate")
	gate.ship_id = galaxy.ids.next_ship()
	gate.name = "Gate"
	system.add_object(gate)
	drive = gate.get_component(JumpDrive)


func after_each() -> void:
	NetworkTime._tick = _saved_tick  # netfox doesn't run in tests: the pilot reads this one.


## The vortex mouth's frame: centre at the origin, the cone along -Z.
func _mouth() -> Transform3D:
	return (gate.get_node("VortexMouth") as Node3D).global_transform.orthonormalized()


## An NPC at the controls of a Starfury at [param local] (the mouth's frame),
## moving at [param velocity] (also the mouth's frame).
func _npc(local: Vector3, velocity := Vector3.ZERO) -> Character:
	var mouth := _mouth()
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	fighter.ship_id = galaxy.ids.next_ship()
	fighter.name = "Traveller"
	fighter.faction_id = b5.faction_id
	system.add_ship(fighter)
	fighter.place(Transform3D(mouth.basis, mouth * local))
	fighter.linear_velocity = mouth.basis * velocity
	fighter.destroyed.connect(func(o: SpaceObject) -> void: _lost.append(o.name))
	var pilot := fighter.spawn_crew(Character.pilot_data("Navigator", b5.faction_id, 1, galaxy.ids.next_pilot()))
	assert_true((fighter.get_node("Consoles/Cockpit") as Console).occupy(pilot), "at the helm")
	return pilot


## Runs [param count] ticks from [param tick], keeping NetworkTime.tick in step.
func _run(count: int, tick: int, per_frame := 4) -> int:
	var batch := 20
	var done := 0
	while done < count:
		NetworkTime._tick = tick + done
		await Ticks.run(batch, tick + done, per_frame)
		done += batch
	NetworkTime._tick = tick + done
	return tick + done


func _vortex_open(tick: int) -> bool:
	var point := drive.jump_point()
	return point != null and (point.get_component(VortexTimeline) as VortexTimeline).is_open(tick)


## Opens the gate at [param tick] and runs until its vortex is fully open.
func _open_gate(tick: int) -> int:
	assert_true(drive.open(tick))
	while not _vortex_open(tick) and tick < 600:
		tick = await _run(20, tick)
	assert_true(_vortex_open(tick), "open")
	return tick


## The ship with [param ship_id] in hyperspace, or null.
func _in_hyperspace(ship_id: int) -> Ship:
	for s in hyperspace.get_ships():
		if s.ship_id == ship_id and not s.is_queued_for_deletion():
			return s
	return null


## Flies [param pilot] into the open vortex by thread_vortex alone, up to
## [param seconds]; true once its ship arrives in hyperspace.
func _thread(pilot: Character, tick: int, seconds: float) -> bool:
	var id := pilot.current_ship.ship_id
	pilot.ai_pilot.thread_vortex(drive.jump_point())
	var until := tick + roundi(seconds * 60.0)
	while tick < until and _in_hyperspace(id) == null and _lost.is_empty():
		tick = await _run(20, tick)
	return _in_hyperspace(id) != null


## Keeps the gate from closing its unused vortex after 30 s: a long way round
## takes longer (on a TRAVEL order the pilot waits at the approach point).
func _hold_open() -> void:
	(gate.get_component(JumpGateControl) as JumpGateControl).idle_close_seconds = 600.0


# Threading the mouth ---------------------------------------------------------

func test_from_the_approach_point_it_goes_straight_in() -> void:
	var pilot := _npc(Vector3(0, 0, NpcTravel.APPROACH_DISTANCE))
	var tick := await _open_gate(100)
	assert_true(await _thread(pilot, tick, 40.0), "in hyperspace")
	assert_eq(_lost, [], "never touched the vortex")


func test_a_shuttle_drifting_as_it_goes_in_keeps_its_nose_on_the_mouth() -> void:
	# It turned after the drift, slowly, and tumbled in with its escorts scattered.
	var tick := await _open_gate(100)
	var mouth := _mouth()
	var shuttle: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
	shuttle.ship_id = galaxy.ids.next_ship()
	shuttle.faction_id = b5.faction_id
	system.add_ship(shuttle)
	shuttle.place(Transform3D(mouth.basis, mouth * Vector3(0, 0, 5000)))
	shuttle.linear_velocity = mouth.basis * Vector3(0, 8, -240)
	var pilot := shuttle.spawn_crew(Character.pilot_data("Trader", b5.faction_id, 1, galaxy.ids.next_pilot()))
	if pilot.current_console == null:
		ShipLaunch.helm_console(shuttle).occupy(pilot)
	pilot.ai_pilot.thread_vortex(drive.jump_point())
	var furthest := 0.0
	for i in 40:
		tick = await _run(20, tick)
		if not is_instance_valid(shuttle) or shuttle.rides.entry or shuttle.is_queued_for_deletion():
			break
		furthest = maxf(furthest, (-shuttle.global_basis.z).angle_to(-mouth.basis.z))
	assert_lt(rad_to_deg(furthest), 10.0, "off the way in")
	assert_eq(_lost, [])


func test_from_the_side_in_front_it_lines_up_first() -> void:
	# Level with the rim and outside it: straight at the mouth's middle would
	# clip the rim, so it lines up on the axis first.
	var pilot := _npc(Vector3(2600, -900, 900))
	_hold_open()
	var tick := await _open_gate(100)
	assert_true(await _thread(pilot, tick, 90.0), "in hyperspace")
	assert_eq(_lost, [])


func test_from_beside_the_cone_it_goes_round_to_the_front() -> void:
	# Behind the mouth's plane, beside the cone: round the rim, not through the wall.
	var pilot := _npc(Vector3(-3200, 400, -2500))
	_hold_open()
	var tick := await _open_gate(100)
	assert_true(await _thread(pilot, tick, 120.0), "in hyperspace")
	assert_eq(_lost, [])


func test_coming_in_fast_at_the_rim_it_brakes_and_reaims() -> void:
	# 300 m/s straight at the rim from 6 km out: flown straight on, it dies.
	var at := Vector3(900, 0, 6000)
	var velocity := (Vector3(2425, 0, 0) - at).normalized() * 300.0
	var pilot := _npc(at, velocity)
	_hold_open()
	var tick := await _open_gate(100)
	var hazard := drive.jump_point().get_component(VortexHazard) as VortexHazard
	var mouth := hazard.frame_at(tick)
	var ship := pilot.current_ship
	var straight := VortexApproach.predict(hazard, mouth.affine_inverse() * ship.global_position,
			mouth.basis.inverse() * ship.linear_velocity, ship.visual_radius(), 60.0)
	assert_false(straight.safe, "the test's start: flown straight on, it would not make it")
	assert_true(await _thread(pilot, tick, 120.0), "in hyperspace")
	assert_eq(_lost, [])


# What it wants, case by case (VortexEntry.wanted_velocity) -----------------------------

const RADIUS := 10.0
const BRAKE := 11.0


func _hazard() -> VortexHazard:
	return autofree(VortexHazard.new())  # The gate's vortex, fully open: its defaults.


func test_lined_up_it_goes_in_only_while_open() -> void:
	var h := _hazard()
	var open := VortexEntry.wanted_velocity(h, Vector3(20, 0, VortexEntry.STAGE), Vector3.ZERO, RADIUS, BRAKE, true)
	assert_almost_eq(open.z, -VortexEntry.ENTRY_SPEED, 0.01, "in")
	var shut := VortexEntry.wanted_velocity(h, Vector3(20, 0, VortexEntry.STAGE), Vector3.ZERO, RADIUS, BRAKE, false)
	assert_gte(shut.z, 0.0, "waits at STAGE while not fully open")
	var closing := VortexEntry.wanted_velocity(h, Vector3(0, 0, 800), Vector3(0, 0, -150), RADIUS, BRAKE, false)
	assert_gt(closing.z, 0.0, "on its way in when it stops being open: back out")


func test_lined_up_far_out_it_closes_fast_and_slows_to_entry_speed_by_stage() -> void:
	# Slice 4's real trip: Sol's exit opened as the ship came within 15 km of the
	# beacon, lined up 13 km out, and it crawled in at ENTRY_SPEED for 85 s.
	var far := 12000.0
	var w := VortexEntry.wanted_velocity(_hazard(), Vector3(0, 0, far), Vector3(0, 0, -400), RADIUS, BRAKE, true)
	var can_brake := sqrt(VortexEntry.ENTRY_SPEED ** 2 + 2.0 * BRAKE * (far - VortexEntry.STAGE))
	assert_almost_eq(w.z, -can_brake, 0.5, "as fast in as it can still slow to ENTRY_SPEED by STAGE")
	var near := VortexEntry.wanted_velocity(_hazard(), Vector3(0, 0, VortexEntry.STAGE - 200.0), Vector3(0, 0, -150),
			RADIUS, BRAKE, true)
	assert_almost_eq(near.z, -VortexEntry.ENTRY_SPEED, 0.01, "inside STAGE: ENTRY_SPEED")
	# Drifting across faster than the slack allows: not lined up, so no fast run
	# in; it closes on STAGE at no more than cruise and steers back to the axis.
	var drifting := VortexEntry.wanted_velocity(_hazard(), Vector3(250, 0, far), Vector3(120, 0, -400), RADIUS, BRAKE, true)
	assert_gte(drifting.z, -Steering.CRUISE_SPEED - 0.01, "no faster in than cruise")
	assert_lt(drifting.x, 0.0, "back toward the axis")


func test_on_the_axis_just_outside_the_mouth_it_keeps_going_in() -> void:
	# Within its radius plus the margin of the plane: not sent round the rim.
	var w := VortexEntry.wanted_velocity(_hazard(), Vector3(5, 0, 30), Vector3(0, 0, -150), RADIUS, BRAKE, true)
	assert_almost_eq(w.z, -VortexEntry.ENTRY_SPEED, 0.01)
	assert_lt(Vector2(w.x, w.y).length(), 5.0, "no swerve")


func test_drifting_toward_the_rim_it_does_not_go_in() -> void:
	# Coming in, but drifting so fast it would cross outside the window.
	var at := Vector3(1200, 0, 1400)
	var velocity := Vector3(140, 0, -40)
	var look := VortexApproach.predict(_hazard(), at, velocity, RADIUS, 60.0)
	assert_false(look.safe, "this way misses the window")
	var w := VortexEntry.wanted_velocity(_hazard(), at, velocity, RADIUS, BRAKE, true)
	assert_gte(w.z, -0.01, "brakes rather than go in")
	assert_lt(w.x, 0.0, "and re-aims at the axis")


## #93: 300 m off the axis or 15 m/s of drift kept it out of a mouth over 4 km across.
func test_off_the_axis_and_drifting_it_goes_in_if_it_crosses_well_inside() -> void:
	var w := VortexEntry.wanted_velocity(_hazard(), Vector3(800, 0, 2000), Vector3(40, 0, -100), RADIUS, BRAKE, true)
	assert_lt(w.z, -100.0, "in")
	assert_lt(w.x, 40.0, "and drifts less on the way")


func test_it_goes_in_by_the_nearest_way_through_the_mouth() -> void:
	var h := _hazard()
	assert_almost_eq(VortexEntry.nearest_lane(h, Vector3(700, 0, 3000), Vector3.ZERO), Vector2(700, 0),
			Vector2.ONE, "straight ahead of where it is")
	var aside := VortexEntry.nearest_lane(h, Vector3(6000, 0, 3000), Vector3.ZERO)
	assert_gt(aside.x, 1000.0, "from the side, not all the way to the axis")
	assert_true(VortexApproach.in_window(h, Vector3(aside.x, aside.y, 0.0), 200.0), "well inside")


## A lane 1.4 km off the axis, fine for a fighter, is too near the rim for a capital ship: it held there for good.
func test_a_capital_waiting_well_off_the_axis_goes_in() -> void:
	_hold_open()
	var tick := await _open_gate(100)
	var pilot := _big_ship(&"b5:hyperion", Vector3(1380, 0, 1550))
	pilot.ai_pilot.fly_to(pilot.current_ship.global_position)  # Its place to wait: it goes in ahead of it.
	assert_true(await _thread(pilot, tick, 150.0), "in hyperspace")
	assert_eq(_lost, [])


func test_behind_the_mouth_it_goes_out_then_forward() -> void:
	var h := _hazard()
	var out := VortexEntry.wanted_velocity(h, Vector3(2600, 0, -2000), Vector3.ZERO, RADIUS, BRAKE, true)
	assert_gt(out.x, 0.0, "away from the cone")
	assert_almost_eq(out.z, 0.0, 0.01, "not forward yet: the rim is in the way")
	var round := VortexEntry.wanted_velocity(h, Vector3(6000, 0, -2000), Vector3.ZERO, RADIUS, BRAKE, true)
	assert_gt(round.z, 0.0, "clear of the rim: forward")
	assert_almost_eq(round.x, 0.0, 0.01)


# On a TRAVEL order -------------------------------------------------------------

func _travel(pilot: Character) -> Objective:
	return galaxy.state.objectives.assign(Objective.Type.TRAVEL, 0, pilot.pilot_id, b5.faction_id,
			{"destination": "Elsewhere"}, "Travel to Elsewhere")


func test_the_travel_tree_enters_after_the_vortex_opens() -> void:
	var tree: BehaviorTree = load("res://ai/trees/travel.tres")
	var legs: BTTask = tree.root_task
	var gate_leg := legs.get_child(legs.get_child_count() - 1) as BTSubtree
	var origin: BTTask = gate_leg.subtree.root_task
	assert_eq(origin.get_child(origin.get_child_count() - 1).get_script(),
			load("res://ai/tasks/travel/enter_vortex.gd"), "after AwaitVortex")
	assert_eq(legs.get_child(0).get_script(), load("res://ai/tasks/travel/ride_in.gd"),
			"riding in comes first: hands off until hyperspace takes it")


func test_an_npc_on_a_travel_order_goes_into_hyperspace() -> void:
	var pilot := _npc(Vector3(300, 600, 2600))
	var id := pilot.current_ship.ship_id
	var order := _travel(pilot)
	var tick := 100
	while tick < 100 + 60 * 120 and _in_hyperspace(id) == null and _lost.is_empty():
		tick = await _run(60, tick)
	assert_not_null(_in_hyperspace(id), "in hyperspace")
	assert_eq(_lost, [])
	assert_eq(order.state, Objective.State.FILLED, "still travelling: it has yet to cross")


## In an unattended Sandbox (2026-12-25) shuttles flew into the blue exit of a gate open for ships
## arriving: nothing took them, the gate never closed with them in it, and nobody got through again.
func test_it_keeps_out_of_a_gate_open_for_a_ship_arriving() -> void:
	var ship: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
	ship.ship_id = galaxy.ids.next_ship()
	ship.faction_id = b5.faction_id
	system.add_ship(ship)
	ship.place(Transform3D(_mouth().basis, _mouth() * Vector3(0, 0, 2600)))
	ship.destroyed.connect(func(o: SpaceObject) -> void: _lost.append(o.name))
	var pilot := ship.spawn_crew(Character.pilot_data("P", b5.faction_id, 1, galaxy.ids.next_pilot()))
	assert_true((ship.get_node("Consoles/ConsoleHelm") as Console).occupy(pilot))
	var id := ship.ship_id
	_travel(pilot)
	assert_true(drive.open_from_hyperspace(100, Transform3D(Basis(), Vector3(0, 0, 5000))))
	var tick := 100
	var nearest := INF
	var control: JumpGateControl = gate.get_component(JumpGateControl)
	while tick < 100 + 60 * 180 and drive.target == TimedEffect.Target.OPEN:
		if tick < 100 + 60 * 60:
			control.arrival(ship, Vector3(0, 0, 5000), tick)  # As if one is still on its way there.
		tick = await _run(20, tick)
		nearest = minf(nearest, (_mouth().affine_inverse() * ship.global_position).z)
	assert_gt(nearest, 500.0, "waits outside")
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "so the gate closes, unused")
	while tick < 100 + 60 * 400 and _in_hyperspace(id) == null and _lost.is_empty():
		tick = await _run(60, tick)
	assert_eq(_lost, [])
	assert_not_null(_in_hyperspace(id), "and goes in once the gate opens for it")


## Two heavy, slow cargo shuttles that wait for the gate together (#63 slice 3): at one
## point they jammed, missed every opening, and were caught as it closed.
func test_two_shuttles_waiting_for_the_gate_go_in_by_one_opening() -> void:
	var ids := []
	var pilots: Array[Character] = []
	for i in 2:
		var ship: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
		ship.ship_id = galaxy.ids.next_ship()
		ship.faction_id = b5.faction_id
		system.add_ship(ship)
		ship.place(Transform3D(_mouth().basis, _mouth() * Vector3(0, 80 * i, 3500 + 200 * i)))
		ship.destroyed.connect(func(o: SpaceObject) -> void: _lost.append(o.name))
		pilots.append(ship.spawn_crew(Character.pilot_data("P%d" % i, b5.faction_id, 1, galaxy.ids.next_pilot())))
		assert_true((ship.get_node("Consoles/ConsoleHelm") as Console).occupy(pilots[i]))
		ids.append(ship.ship_id)
	assert_true(drive.open(0) and drive.close(30))  # Recharging: both get there first.
	for pilot in pilots:
		_travel(pilot)
	var tick := 100
	while tick < 60 * 200 and not ids.all(func(id: int) -> bool: return _in_hyperspace(id) != null) and _lost.is_empty():
		tick = await _run(60, tick, 10)
	assert_eq(_lost, [])
	for id: int in ids:
		assert_not_null(_in_hyperspace(id), "in hyperspace by the first opening")


## A medium freighter (217 m wide, 325 m long) at the controls of an NPC, at [param local]
## before the mouth.
func _freighter(local: Vector3) -> Character:
	return _big_ship(&"b5:ea_freighter_medium", local)


func _big_ship(craft: StringName, local: Vector3) -> Character:
	var ship: Ship = Content.instantiate(craft)
	ship.ship_id = galaxy.ids.next_ship()
	ship.faction_id = b5.faction_id
	system.add_ship(ship)
	ship.place(Transform3D(_mouth().basis, _mouth() * local))
	ship.destroyed.connect(func(o: SpaceObject) -> void: _lost.append(o.name))
	var id := galaxy.ids.next_pilot()
	var pilot := ship.spawn_crew(Character.pilot_data("Hauler %d" % id, b5.faction_id, 1, id))
	for helm in ship.find_children("*", "HelmCapability", true, false):
		(helm.get_parent() as Console).occupy(pilot)
	assert_not_null(pilot.current_console, "at the helm")
	return pilot


func test_big_ships_wait_for_the_gate_clear_of_each_other() -> void:
	var places: Array[Vector3] = []
	for i in 9:
		# In turn from the middle, the left and the right.
		var pilot := _freighter(Vector3([0, -900, 900][i % 3] * (1 + i / 3), 0, 6000 + 400 * (i % 2)))
		NpcTravel.fly_to_approach(pilot, gate)
		places.append(_mouth().affine_inverse() * pilot.ai_pilot.current_target())
		var size := 2.0 * pilot.current_ship.visual_radius()
		for j in i:
			assert_gt(places[i].distance_to(places[j]), size, "%d and %d" % [i, j])
	assert_almost_eq(places[0], Vector3(0, 0, NpcTravel.APPROACH_DISTANCE), Vector3.ONE, "the first in the middle")
	assert_lt(places[1].x, -300.0, "on the side it comes from")
	assert_gt(places[2].x, 300.0, "and the other")


## How near two ships come that set off together, each straight to its place.
func _passing(from_a: Vector3, to_a: Vector3, from_b: Vector3, to_b: Vector3) -> float:
	var least := INF
	for s in range(0, 12000, 10):
		least = minf(least, from_a.move_toward(to_a, s).distance_to(from_b.move_toward(to_b, s)))
	for s in 1000:  # Or the one behind catching up as the first brakes.
		least = minf(least, from_a.lerp(to_a, s / 999.0).distance_to(from_b.lerp(to_b, s / 999.0)))
	return least


## The first to come had the middle place, and the next one beside it: a Starfury from the
## side flew 21 m past the one waiting on its way (2026-12-25).
func test_a_ship_does_not_wait_in_the_way_of_another() -> void:
	var first := _npc(Vector3(6000, 0, 3000))
	NpcTravel.fly_to_approach(first, gate)
	var second := _npc(Vector3(300, 0, 9000))
	NpcTravel.fly_to_approach(second, gate)
	var place := second.ai_pilot.current_target()
	var passes := Geometry3D.get_closest_point_to_segment(place, first.current_ship.global_position,
			first.ai_pilot.current_target())
	assert_gt(passes.distance_to(place), 100.0)


func test_a_ship_does_not_fly_past_one_waiting() -> void:
	var first := _npc(Vector3(0, 0, 6000))
	NpcTravel.fly_to_approach(first, gate)
	var waiting := _npc(Vector3(-300, 0, 6000))
	NpcTravel.fly_to_approach(waiting, gate)
	first.ai_pilot.fly_to(_mouth() * Vector3(0, 0, 50000))  # It has gone: the middle is free.
	var late := _npc(Vector3(-6000, 0, 2000))
	NpcTravel.fly_to_approach(late, gate)
	var there := waiting.ai_pilot.current_target()
	var passes := Geometry3D.get_closest_point_to_segment(there, late.current_ship.global_position,
			late.ai_pilot.current_target())
	assert_gt(passes.distance_to(there), 100.0)


func test_a_ship_already_beside_another_only_comes_no_nearer() -> void:
	var other := {"at": Vector3.ZERO, "to": Vector3.ZERO, "gap": 100.0}
	assert_eq(NpcTravel._way_clear(Vector3(40, 0, 0), Vector3(400, 0, 0), other), 1.0, "away from it")
	assert_lt(NpcTravel._way_clear(Vector3(40, 0, 0), Vector3(-400, 0, 0), other), 0.1, "through it")


## Five from one line: the first crossed its neighbour to the middle and they bumped.
func test_big_ships_side_by_side_do_not_cross() -> void:
	var from: Array[Vector3] = []
	var to: Array[Vector3] = []
	var size := 0.0
	for i in 5:
		var pilot := _freighter(Vector3(600 * i - 1200, 0, 7000 + 200 * i))
		NpcTravel.fly_to_approach(pilot, gate)
		from.append(pilot.current_ship.global_position)
		to.append(pilot.ai_pilot.current_target())
		size = 2.0 * pilot.current_ship.visual_radius()
		for j in i:
			assert_gt(_passing(from[i], to[i], from[j], to[j]), 0.95 * size, "%d and %d" % [i, j])


func test_a_fighter_waits_as_near_as_before() -> void:
	NpcTravel.fly_to_approach(_npc(Vector3(0, 0, 6000)), gate)
	var second := _npc(Vector3(500, 0, 6000))
	NpcTravel.fly_to_approach(second, gate)
	var place := _mouth().affine_inverse() * second.ai_pilot.current_target()
	assert_almost_eq(Vector2(place.x, place.y).length(), NpcTravel.SPOT_RING, 1.0)


## They met on the way to places 140 to 200 m apart, and were thrown kilometres off
## (2026-12-24).
func test_three_freighters_go_in_by_one_opening_without_touching() -> void:
	var pilots: Array[Character] = []
	var ships: Array[Ship] = []
	for i in 3:
		pilots.append(_freighter(Vector3(500 * i - 500, 300 * i, 4500 + 500 * i)))
		ships.append(pilots[i].current_ship)
	var ids := ships.map(func(s: Ship) -> int: return s.ship_id)
	assert_true(drive.open(0) and drive.close(30))  # Recharging: all get there first.
	for pilot in pilots:
		_travel(pilot)
	var nearest := INF
	var tick := 100
	while tick < 60 * 230 and not ids.all(func(id: int) -> bool: return _in_hyperspace(id) != null) and _lost.is_empty():
		tick = await _run(60, tick, 10)
		var outside := ships.filter(func(s: Variant) -> bool:
				return is_instance_valid(s) and not s.is_queued_for_deletion() and s.rides.entry == null)
		for i in outside.size():
			for j in i:
				nearest = minf(nearest, outside[i].global_position.distance_to(outside[j].global_position))
	assert_eq(_lost, [])
	for id: int in ids:
		assert_not_null(_in_hyperspace(id), "in hyperspace by the first opening")
	assert_gt(nearest, 325.0, "never within a hull's length")


func test_a_pilot_that_held_elsewhere_is_not_settled_at_the_gate_yet() -> void:
	var pilot := _npc(Vector3(0, 0, NpcTravel.APPROACH_DISTANCE + 6000.0))
	pilot.ai_pilot.fly_to(pilot.current_ship.global_position)
	var tick := await _run(60, 100)
	assert_true(pilot.ai_pilot.is_done(), "holding where it was")
	NpcTravel.fly_to_approach(pilot, gate)
	assert_false(pilot.ai_pilot.is_done(), "6 km to go")
	tick = await _run(20, tick)
	assert_false(NpcTravel.settled(pilot, gate), "not at the gate: it doesn't ask yet")


## Its nose is held to the mouth close to its place, so it brakes sideways there.
func test_a_fighter_coming_from_the_side_settles_before_the_gate() -> void:
	var pilot := _npc(Vector3(6000, 0, NpcTravel.APPROACH_DISTANCE))
	NpcTravel.fly_to_approach(pilot, gate)
	var tick := 100
	while tick < 60 * 120 and not NpcTravel.settled(pilot, gate):
		tick = await _run(30, tick)
	gut.p("settled after %d s" % (tick / 60))
	assert_true(NpcTravel.settled(pilot, gate), "within two minutes")


func test_a_vortex_about_to_close_unused_is_not_entered() -> void:
	var pilot := _npc(Vector3(0, 0, NpcTravel.APPROACH_DISTANCE))
	var ship := pilot.current_ship
	pilot.ai_pilot.keep_station(ship.global_position)
	var tick := await _open_gate(100)
	tick = await _run(60 * 21, tick)  # It closes after 30 s; the way in takes over 10.
	assert_true(_vortex_open(tick), "still open")
	pilot.ai_pilot.thread_vortex(drive.jump_point())
	tick = await _run(60 * 14, tick)
	assert_eq(_lost, [])
	assert_eq(drive.target, TimedEffect.Target.CLOSED, "closed unused")
	assert_true(is_instance_valid(ship) and ship.rides.entry == null, "kept out")
	assert_gt((_mouth().affine_inverse() * ship.global_position).z, 1000.0)


func test_a_vortex_closing_before_it_is_in_leaves_it_outside() -> void:
	var pilot := _npc(Vector3(0, 0, NpcTravel.APPROACH_DISTANCE))
	var ship := pilot.current_ship
	_travel(pilot)
	var tick := 100
	while tick < 100 + 60 * 60 and not _vortex_open(tick):
		tick = await _run(20, tick)
	assert_true(_vortex_open(tick))
	# On its way in, a kilometre out, the gate closes (its maker destroyed would
	# collapse it the same way).
	var mouth := _mouth()
	while tick < 100 + 60 * 90 and (mouth.affine_inverse() * ship.global_position).z > 1000.0:
		tick = await _run(4, tick, 4)
	assert_lt((mouth.affine_inverse() * ship.global_position).z, 1100.0, "on its way in")
	assert_true(drive.close(tick))
	tick = await _run(60 * 30, tick)  # It coasts past the mouth's place, and comes back.
	assert_eq(_lost, [], "kept out of the collapse")
	assert_true(is_instance_valid(ship) and ship.rides.entry == null, "not taken in")
	assert_lt(ship.global_position.distance_to(NpcTravel.approach_point(gate)), 400.0,
			"back to the approach point, to ask again once the gate recharges")


## Runs until [param ship] is within [param z] of the mouth's plane on its way
## in, from [param tick]; the tick then.
func _until_in_front(ship: Ship, z: float, tick: int) -> int:
	var mouth := _mouth()
	while tick < 100 + 60 * 90 and (mouth.affine_inverse() * ship.global_position).z > z:
		tick = await _run(1, tick, 1)
	return tick


func test_a_vortex_closing_just_before_it_is_in_leaves_it_outside() -> void:
	# 250 m out at 200 m/s: it can't stop before the plane, but the collapse
	# (0.88 s) is over before it gets there; it must not fly on in meanwhile.
	var pilot := _npc(Vector3(0, 0, NpcTravel.APPROACH_DISTANCE))
	var ship := pilot.current_ship
	_travel(pilot)
	var tick := 100
	while tick < 100 + 60 * 60 and not _vortex_open(tick):
		tick = await _run(20, tick)
	tick = await _until_in_front(ship, 250.0, tick)
	assert_lt((_mouth().affine_inverse() * ship.global_position).z, 260.0, "on its way in")
	assert_true(drive.close(tick))
	tick = await _run(60 * 5, tick)
	assert_eq(_lost, [], "kept out of the collapse")
	assert_true(is_instance_valid(ship) and ship.rides.entry == null, "not taken in")


func test_a_gate_destroyed_while_it_goes_in_is_survived() -> void:
	# Its vortex collapses with it; there is no gate to go back to.
	var pilot := _npc(Vector3(0, 0, NpcTravel.APPROACH_DISTANCE))
	var ship := pilot.current_ship
	_travel(pilot)
	var tick := 100
	while tick < 100 + 60 * 60 and not _vortex_open(tick):
		tick = await _run(20, tick)
	tick = await _until_in_front(ship, 700.0, tick)
	var mouth := _mouth()
	gate.destroy()
	tick = await _run(60 * 25, tick)
	assert_eq(_lost, [], "kept out of the collapse")
	assert_true(is_instance_valid(ship) and ship.rides.entry == null, "not taken in")
	assert_lt(ship.linear_velocity.length(), 20.0, "holding, not coasting on")
	assert_gt((mouth.affine_inverse() * ship.global_position).z, -300.0, "near where it was")


func test_an_order_cancelled_while_it_goes_in_stops_it() -> void:
	var pilot := _npc(Vector3(0, 0, NpcTravel.APPROACH_DISTANCE))
	var ship := pilot.current_ship
	var order := _travel(pilot)
	var tick := 100
	while tick < 100 + 60 * 60 and not _vortex_open(tick):
		tick = await _run(20, tick)
	tick = await _until_in_front(ship, 1200.0, tick)
	galaxy.state.objectives.cancel(order.id)
	tick = await _run(60 * 15, tick)
	assert_eq(_lost, [])
	assert_null(_in_hyperspace(ship.ship_id), "did not go on in")
	assert_gt((_mouth().affine_inverse() * ship.global_position).z, 500.0, "held outside")
