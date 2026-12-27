extends GutTest
## NPC pilots keep out of a jump vortex they aren't told to enter (issue 9): its walls destroy
## a ship and its yellow mouth takes one to hyperspace. Flying to a waypoint or fighting across
## one, they flew straight into it (found 2026-12-24). Entering is test_npc_vortex_entry.gd.

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System
var hyperspace: System
var gate: SpaceObject
var _saved_tick := 0
var _lost := []  # Ships destroyed during the test.


func before_each() -> void:
	_saved_tick = NetworkTime._tick
	_lost.clear()
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "Origin"
	galaxy.zones.add_system(system)
	hyperspace = Content.instantiate(Zones.HYPERSPACE)
	galaxy.zones.add_system(hyperspace)
	gate = Content.instantiate(&"b5:jump_gate")
	gate.ship_id = galaxy.ids.next_ship()
	system.add_object(gate)
	(gate.get_component(JumpGateControl) as JumpGateControl).idle_close_seconds = 600.0


func after_each() -> void:
	NetworkTime._tick = _saved_tick


## The vortex mouth's frame: centre at the origin, the cone along -Z.
func _mouth() -> Transform3D:
	return (gate.get_node("VortexMouth") as Node3D).global_transform.orthonormalized()


func _ship(id: StringName, side: String, local: Vector3, velocity := Vector3.ZERO) -> Ship:
	var faction := galaxy.factions.find_by_name(side)
	if faction == null:
		faction = galaxy.factions.create(side)
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	ship.name = side
	ship.faction_id = faction.faction_id
	system.add_ship(ship)
	ship.place(Transform3D(_mouth().basis, _mouth() * local))
	ship.linear_velocity = _mouth().basis * velocity
	ship.destroyed.connect(func(o: SpaceObject) -> void: _lost.append(o.name))
	return ship


func _pilot(ship: Ship) -> Character:
	var pilot := ship.spawn_crew(Character.pilot_data("Pilot", ship.faction_id, 1, galaxy.ids.next_pilot()))
	(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	return pilot


func _run(seconds: float, tick: int) -> int:
	for i in ceili(seconds * 3.0):
		NetworkTime._tick = tick
		await Ticks.run(20, tick, 10)
		tick += 20
	NetworkTime._tick = tick
	return tick


func _open_gate(tick := 100) -> int:
	assert_true((gate.get_component(JumpDrive) as JumpDrive).open(tick))
	return await _run(6.0, tick)


func _hazard() -> VortexHazard:
	return (gate.get_component(JumpDrive) as JumpDrive).jump_point().get_component(VortexHazard)


## Flies until [param ship] is within 300 m of [param local], is lost, or time is up.
func _fly(ship: Ship, local: Vector3, tick: int, seconds: float) -> void:
	var until := tick + seconds * 60.0
	while tick < until and _lost.is_empty() and hyperspace.get_ships().is_empty() \
			and ship.global_position.distance_to(_mouth() * local) > 300.0:
		tick = await _run(1.0, tick)
	gut.p("ended after %d s" % ((tick - until) / 60.0 + seconds))
	assert_eq(_lost, [], "not destroyed")
	assert_eq(hyperspace.get_ships().size(), 0, "not taken to hyperspace")


func test_a_waypoint_across_the_vortex_is_flown_to_round_it() -> void:
	var ship := _ship(&"b5:aurora_starfury", "Us", Vector3(3000, 0, -5000))
	var pilot := _pilot(ship)
	var tick := await _open_gate()
	var there := Vector3(-3000, 0, -5000)
	pilot.ai_pilot.fly_to(_mouth() * there)
	await _fly(ship, there, tick, 90.0)
	if _lost.is_empty():
		assert_lt(ship.global_position.distance_to(_mouth() * there), 300.0, "it got there")


func test_a_waypoint_behind_the_vortex_does_not_take_it_in_through_the_mouth() -> void:
	var ship := _ship(&"b5:aurora_starfury", "Us", Vector3(0, 0, 2000))
	var pilot := _pilot(ship)
	var tick := await _open_gate()
	pilot.ai_pilot.fly_to(_mouth() * Vector3(0, 0, -16000))
	await _fly(ship, Vector3(0, 0, -16000), tick, 40.0)
	if _lost.is_empty() and hyperspace.get_ships().is_empty():
		assert_lt((_mouth().affine_inverse() * ship.global_position).z, -1000.0, "on its way past")


func test_a_pilot_fights_round_the_vortex() -> void:
	var ship := _ship(&"b5:aurora_starfury", "Us", Vector3(2500, 0, -5000))
	var pilot := _pilot(ship)
	var enemy := _ship(&"b5:raider_fighter", "Them", Vector3(-2500, 0, -5000))
	var tick := await _open_gate()
	pilot.ai_pilot.engage(enemy)
	await _fly(ship, Vector3(-2500, 0, -5000), tick, 45.0)


func test_a_vortex_opening_in_front_of_it_is_turned_away_from() -> void:
	# On its way at speed when the gate starts to open.
	var ship := _ship(&"b5:aurora_starfury", "Us", Vector3(4000, 0, -5000), Vector3(-200, 0, 0))
	var pilot := _pilot(ship)
	pilot.ai_pilot.fly_to(_mouth() * Vector3(-4000, 0, -5000))
	assert_true((gate.get_component(JumpDrive) as JumpDrive).open(100))
	await _fly(ship, Vector3(-4000, 0, -5000), 100, 45.0)


func test_a_fast_pilot_does_not_drift_into_the_wall() -> void:
	# The way to its enemy is clear, but its speed carries it at the wall.
	var tick := await _open_gate()
	var ship := _ship(&"b5:aurora_starfury", "Us", Vector3(3000, 0, -5000), Vector3(-300, 0, 0))
	var pilot := _pilot(ship)
	var enemy := _ship(&"b5:raider_fighter", "Them", Vector3(3000, 0, -9000))
	pilot.ai_pilot.engage(enemy)
	await _fly(ship, Vector3(3000, 0, -9000), tick, 25.0)


func test_an_enemy_inside_the_vortex_is_waited_for_outside() -> void:
	await _open_gate()
	var ship := _ship(&"b5:aurora_starfury", "Us", Vector3(3000, 0, -5000))
	var way := system.hull_avoidance.way_round(ship, _mouth() * Vector3(0, 0, -5000), true)
	assert_false(way.is_empty(), "not straight in after it")
	if not way.is_empty():
		assert_true(way.get("stop", false), "it waits there")
		assert_gt(VortexAvoidance.room(_hazard(), way.corner), ship.visual_radius() + VortexAvoidance.CLEARANCE)


## Followed corner by corner, its ways reach the target and never come near the vortex.
func test_every_way_round_keeps_clear_and_gets_there() -> void:
	await _open_gate()
	var hazard := _hazard()
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var radius := 10.0
	var asked := 0
	for i in 60:
		var a := Vector3(rng.randf_range(-3000, 3000), rng.randf_range(-3000, 3000), rng.randf_range(-15000, 3000))
		var b := Vector3(rng.randf_range(-3000, 3000), rng.randf_range(-3000, 3000), rng.randf_range(-15000, 3000))
		if VortexAvoidance.room(hazard, a) < 400.0 or VortexAvoidance.room(hazard, b) < 400.0:
			continue
		var at := a
		var legs := 0
		while at != b and legs < 12:
			var next: Vector3 = VortexAvoidance.way_round(hazard, at, b, radius).get("corner", b)
			for s in 101:
				if VortexAvoidance.room(hazard, at.lerp(next, s / 100.0)) <= radius + 50.0:
					fail_test("from %s to %s: leg %s to %s comes too close" % [a, b, at, next])
					return
			at = next
			legs += 1
		assert_eq(at, b, "from %s to %s" % [a, b])
		asked += int(legs > 1)
	assert_gt(asked, 5, "some of them had to go round")


func test_an_enemy_close_to_the_vortex_is_fired_at_from_outside() -> void:
	var tick := await _open_gate()
	var beside := VortexAvoidance._rim(_hazard()) * (1.0 - 5000.0 / _hazard().length) + 40.0
	var ship := _ship(&"b5:aurora_starfury", "Us", Vector3(beside + 1500.0, 0, -5000))
	var pilot := _pilot(ship)
	var enemy := _ship(&"b5:raider_fighter", "Them", Vector3(beside, 0, -5000))
	pilot.ai_pilot.engage(enemy)
	var fired := false
	for i in 60:
		tick = await _run(0.3, tick)
		fired = fired or pilot.ai_pilot.wants_fire()
		if fired or not is_instance_valid(enemy) or enemy.is_queued_for_deletion():
			break
	assert_true(fired, "it shot at it")
	assert_does_not_have(_lost, "Us")


func test_an_idle_pilot_drifting_at_the_vortex_stops_short() -> void:
	var tick := await _open_gate()
	var ship := _ship(&"b5:aurora_starfury", "Us", Vector3(2500, 0, -5000), Vector3(-90, 0, 0))
	_pilot(ship)
	await _run(25.0, tick)
	assert_eq(_lost, [], "not destroyed")


func test_the_way_out_of_the_mouth_is_forward() -> void:
	await _open_gate()
	assert_eq(VortexAvoidance.outward(_hazard(), Vector3(300, 0, 0)), Vector3.BACK)
