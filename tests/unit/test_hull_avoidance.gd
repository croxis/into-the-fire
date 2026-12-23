extends GutTest
## NPC pilots fly round big hulls (HullAvoidance): one told to go to Babylon
## 5's front from beside its back once flew straight into it.

const Ticks := preload("res://tests/unit/ticks.gd")

var system: System
var stepper: ZoneStepper
var b5: Ship


func before_each() -> void:
	stepper = ZoneStepper.new()
	add_child_autofree(stepper)
	system = preload("res://systems/system_template.tscn").instantiate()
	add_child_autofree(system)
	stepper.add_zone(system)
	b5 = Content.instantiate(&"b5:babylon_5")
	system.add_ship(b5)


func _fighter(at: Vector3) -> Ship:
	var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	return ship


func _touches_nothing(way: Array[Vector3]) -> bool:
	var probe := HullProbe.new()
	for i in way.size() - 1:
		if probe.fraction(b5, way[i], way[i + 1], 5.0, 1) != INF:
			return false
	return true


## Where the ship should head: the way round's corner, or the target.
func _heading(ship: Ship, target: Vector3) -> Vector3:
	var way := system.hull_avoidance.way_round(ship, target)
	return target if way.is_empty() else (way.hull as Ship).global_transform * (way.corner as Vector3)


## A trade station with its bay to -Z, and what waits to dock there: 250 m beside its approach point.
func _trade_station(at: Vector3) -> Ship:
	var station: Ship = Content.instantiate(&"b5:ea_trade_station")
	system.add_station(station)
	station.place(Transform3D(Basis(), at))
	return station


func test_a_clear_way_is_flown_straight() -> void:
	await Ticks.run(1, 0)
	var ship := _fighter(Vector3(6000, 0, 0))
	var target := Vector3(6000, 0, -8000)
	assert_eq(_heading(ship, target), target)


func test_it_finds_a_way_round_from_every_side() -> void:
	await Ticks.run(1, 0)
	var front := Vector3(0, 1, -4510)  # The bay's approach point.
	for from: Vector3 in [Vector3(-664, -1014, 3330), Vector3(0, 0, 6000), Vector3(900, 0, 1500),
			Vector3(0, 2000, 3000), Vector3(0, -600, -2000)]:
		var ship := _fighter(from)
		var at := from
		var way: Array[Vector3] = [from]
		while at != front and way.size() < 6:
			ship.place(Transform3D(Basis(), at))
			at = _heading(ship, front)
			way.append(at)
		assert_eq(at, front, "gets there from %s: %s" % [from, way])
		assert_true(_touches_nothing(way), "clear of the hull from %s: %s" % [from, way])
		ship.free()


func test_a_hull_that_is_the_target_is_flown_at() -> void:
	await Ticks.run(1, 0)
	var ship := _fighter(Vector3(0, 0, -20000))
	assert_eq(_heading(ship, Vector3.ZERO), Vector3.ZERO)


func test_it_finds_a_way_to_a_point_close_to_the_hull() -> void:
	await Ticks.run(1, 0)
	var ship := _fighter(Vector3(-2000, 0, -2000))
	var beside := Vector3(513, 0, -2000)  # 30 m off the main cylinder, on its far side.
	assert_false(system.hull_avoidance.way_round(ship, beside).is_empty(), "round, not through")


func test_a_hull_without_a_way_round_does_not_hide_another() -> void:
	# A carrier at the target itself, behind the station.
	await Ticks.run(1, 0)
	var carrier: Ship = Content.instantiate(&"b5:hyperion")
	system.add_ship(carrier)
	carrier.place(Transform3D(Basis(), Vector3(2500, 0, -500)))
	var ship := _fighter(Vector3(-3000, 0, -500))
	assert_eq(system.hull_avoidance.way_round(ship, carrier.global_position).get("hull"), b5)
	# Seen from the other side, the carrier is first in the way, the station the target.
	ship.place(Transform3D(Basis(), Vector3(5000, 0, -500)))
	assert_eq(system.hull_avoidance.way_round(ship, Vector3(0, 0, -500)).get("hull"), carrier)


func test_a_pilot_looks_again_when_its_way_changes() -> void:
	await Ticks.run(1, 0)
	var ship := _fighter(Vector3(-2000, 0, -2000))
	var enemy := _fighter(Vector3(2000, 0, -2000))  # Behind the station.
	var pilot := AiPilot.new()
	var route: Array[Vector3] = [Vector3(-2100, 0, -2000), Vector3(2000, 0, -2000)]
	pilot.follow(route, false)
	pilot.steer(ship)  # Within reach of the first already: on to the second.
	assert_eq(pilot.waypoint_index, 1)
	assert_false(pilot._way_round.is_empty(), "the second is behind the station")
	pilot.fly_to(Vector3(-9000, 0, -2000))
	pilot.engage(enemy)
	pilot.steer(ship)
	assert_false(pilot._way_round.is_empty(), "so is the enemy")
	pilot.disengage()
	pilot.steer(ship)
	assert_true(pilot._way_round.is_empty(), "back to its route: nothing in the way")


func test_a_pilot_fights_round_the_station_not_through_it() -> void:
	await Ticks.run(2, 0)
	var ship := _fighter(Vector3(-1000, 0, -2000))
	var enemy := _fighter(Vector3(3000, 0, -2000))  # The other side of the station.
	var pilot: Character = ship.get_node("CrewMultiplayerSpawner").spawn(Character.pilot_data("Alpha 1", 0, 1, 1))
	(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	ship.contact_monitor = true
	ship.max_contacts_reported = 4
	var touched := []
	ship.body_entered.connect(func(body: Node) -> void: touched.append(body.name))
	var tick := 2
	while tick < 60 * 90 and not AiPilot.line_clear(ship, enemy,
			(enemy.global_position - ship.global_position).normalized(),
			ship.global_position.distance_to(enemy.global_position)):
		pilot.ai_pilot.engage(enemy)
		await Ticks.run(60, tick, 10)
		tick += 60
	gut.p("in sight after %d s" % (tick / 60.0))
	assert_lt(tick, 60 * 90, "it has the enemy in sight")
	assert_eq(touched, [], "and touched nothing")


func test_a_pilot_flies_round_the_station_without_touching_it() -> void:
	await Ticks.run(2, 0)
	var ship := _fighter(Vector3(-664, -1014, 3330))
	var pilot: Character = ship.get_node("CrewMultiplayerSpawner").spawn(Character.pilot_data("Alpha 1", 0, 1, 1))
	(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	ship.contact_monitor = true
	ship.max_contacts_reported = 4
	var touched := []
	ship.body_entered.connect(func(body: Node) -> void: touched.append(body.name))
	var front := Vector3(0, 250, -4510)
	pilot.ai_pilot.fly_to(front)
	var tick := 2
	while ship.global_position.distance_to(front) > 200.0 and tick < 60 * 120:
		await Ticks.run(60, tick, 10)
		tick += 60
	gut.p("there after %d s" % (tick / 60.0))
	assert_lt(ship.global_position.distance_to(front), 200.0, "it got there")
	assert_eq(touched, [], "and touched nothing")


## Its ring is mostly gaps, between four spokes: pilots flew through one from
## behind, as it was clear when they looked, and the next spoke hit them (2026-12-23).
func test_a_turning_ring_is_flown_round_whatever_its_angle() -> void:
	var at := Vector3(30000, 0, 0)
	var station := _trade_station(at)
	await Ticks.run(1, 0)
	var ship := _fighter(at + Vector3(-340, 60, 3000))
	var pilot := AiPilot.new()
	var through := []
	for slot in 8:
		pilot.hold_off(station, ship.global_position, slot)
		for turn in 24:
			(station.get_node("rotation") as Node3D).rotation.z = TAU * turn / 24.0
			if system.hull_avoidance.way_round(ship, pilot.current_target()).is_empty():
				through.append([slot, turn])
	assert_eq(through, [], "never through the ring")
	# In front of it, there is nothing in the way.
	ship.place(Transform3D(Basis(), at + Vector3(-340, 60, -3000)))
	assert_true(system.hull_avoidance.way_round(ship, pilot.current_target()).is_empty())


## A bolt does pass between the spokes: a fight only needs the line.
func test_a_fighter_may_shoot_through_a_turning_ring() -> void:
	var at := Vector3(30000, 0, 0)
	var station := _trade_station(at)
	await Ticks.run(1, 0)
	var ship := _fighter(at + Vector3(280, 0, 1500))
	var clear := 0
	for turn in 24:
		(station.get_node("rotation") as Node3D).rotation.z = TAU * turn / 24.0
		clear += int(system.hull_avoidance.way_round(ship, at + Vector3(280, 0, -1500), true).is_empty())
	assert_between(clear, 12, 23, "at most angles, not when a spoke is there")


func test_shuttles_reach_the_waiting_spot_behind_a_station_untouched() -> void:
	var ships: Array[Ship] = []
	var pilots: Array[Character] = []
	var touched := []
	for i in 6:  # Its ring at another angle for each.
		var at := Vector3(30000 * (i + 1), 0, 0)
		var station := _trade_station(at)
		(station.get_node("rotation") as RotatingSection)._start_angle = TAU / 24.0 * i
		await Ticks.run(1, i)
		var ship: Ship = Content.instantiate(&"b5:ea_shuttle_cargo")
		system.add_ship(ship)
		ship.place(Transform3D(Basis(), at + Vector3(-180, 37, 6300)))
		ship.linear_velocity = Vector3(0, 0, -250)
		var pilot: Character = ship.get_node("CrewMultiplayerSpawner").spawn(Character.pilot_data("Trader", 0, 1, 1))
		(ship.find_children("ConsoleHelm", "", true, false)[0] as Console).occupy(pilot)
		ship.contact_monitor = true
		ship.max_contacts_reported = 4
		ship.body_entered.connect(func(body: Node) -> void: touched.append([i, body.name]))
		assert_true(pilot.ai_pilot.hold_off(station, ship.global_position))
		ships.append(ship)
		pilots.append(pilot)
	var there := func(i: int) -> bool:
		return ships[i].global_position.distance_to(pilots[i].ai_pilot.current_target()) < 100.0
	var tick := 6
	while tick < 60 * 180 and not range(6).all(there):
		await Ticks.run(60, tick, 10)
		tick += 60
	gut.p("there after %d s" % (tick / 60.0))
	assert_true(range(6).all(there), "they got there")
	assert_eq(touched, [], "and touched nothing")
