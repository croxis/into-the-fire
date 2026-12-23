extends GutTest
## HullProbe keeps a probe body per ship: building one from its shapes is what
## costs (the Hyperion's 84, then PvE's Raider carrier, took 0.95 ms; moving them 9 us), and with one
## body for every ship, shots and sight lines near Babylon 5 and a carrier at
## once rebuilt it on almost every question. The server fell to 1 to 9 fps in
## such fights (PvE, 2026-12-14).

var system: System
var stepper: ZoneStepper
var b5: Ship
var carrier: Ship


func before_each() -> void:
	stepper = ZoneStepper.new()
	add_child_autofree(stepper)
	system = preload("res://systems/system_template.tscn").instantiate()
	add_child_autofree(system)
	stepper.add_zone(system)
	b5 = Content.instantiate(&"b5:babylon_5")
	system.add_ship(b5)
	carrier = Content.instantiate(&"b5:hyperion")
	system.add_ship(carrier)
	carrier.place(Transform3D(Basis(), Vector3(0, 0, 20000)))


## A stretch in a ship's own frame that passes through its middle.
const THROUGH_A := Vector3(5, 3, 4000)
const THROUGH_B := Vector3(-5, -3, -4000)


func test_two_hulls_asked_about_in_turn_are_each_built_once() -> void:
	var probe := HullProbe.new()
	for i in 10:
		probe.fraction(b5, THROUGH_A, THROUGH_B, 1.0, 1)
		probe.fraction(carrier, THROUGH_A, THROUGH_B, 1.0, 1)
	assert_eq(probe.builds, 2)


func test_a_new_tick_moves_the_shapes_without_building_again() -> void:
	var probe := HullProbe.new()
	for tick in range(1, 6):
		probe.fraction(b5, THROUGH_A, THROUGH_B, 1.0, tick)
		probe.fraction(carrier, THROUGH_A, THROUGH_B, 1.0, tick)
	assert_eq(probe.builds, 2)


func test_each_hull_answers_as_a_probe_of_its_own_would() -> void:
	var probe := HullProbe.new()
	for tick in range(1, 4):
		for ship: Ship in [b5, carrier, b5]:
			var alone := HullProbe.new().fraction(ship, THROUGH_A, THROUGH_B, 1.0, tick)
			assert_ne(alone, INF, "%s is hit" % ship.name)
			assert_almost_eq(probe.fraction(ship, THROUGH_A, THROUGH_B, 1.0, tick), alone, 1e-6)


## One of the carrier's parts (not its own body) that has a shape.
func _part_of(ship: Ship) -> PhysicsBody3D:
	for body in HullProbe.hull_bodies(ship):
		if body != ship and not body.get_shape_owners().is_empty():
			return body
	return null


func test_a_part_is_met_where_it_is_now() -> void:
	var part := _part_of(carrier)
	assert_not_null(part, "the carrier has parts")
	if part == null:
		return
	var probe := HullProbe.new()
	var away := Vector3(0, 6000, 0)  # In the carrier's frame, far from its hull.
	var across_a := away + Vector3(-500, 0, 0)
	var across_b := away + Vector3(500, 0, 0)
	assert_eq(probe.fraction(carrier, across_a, across_b, 1.0, 1), INF, "nothing out there yet")
	probe.fraction(b5, THROUGH_A, THROUGH_B, 1.0, 1)
	part.global_transform = carrier.global_transform * Transform3D(Basis(), away)
	assert_ne(probe.fraction(carrier, across_a, across_b, 1.0, 2), INF, "the part moved there")
	assert_eq(probe.builds, 2, "moved, not built again")


func test_a_part_gone_is_built_without() -> void:
	var part := _part_of(carrier)
	if part == null:
		fail_test("the carrier has parts")
		return
	var probe := HullProbe.new()
	var away := Vector3(0, 6000, 0)
	part.global_transform = carrier.global_transform * Transform3D(Basis(), away)
	assert_ne(probe.fraction(carrier, away + Vector3(-500, 0, 0), away + Vector3(500, 0, 0), 1.0, 1), INF)
	part.free()
	assert_eq(probe.fraction(carrier, away + Vector3(-500, 0, 0), away + Vector3(500, 0, 0), 1.0, 2), INF)
	assert_ne(probe.fraction(carrier, THROUGH_A, THROUGH_B, 1.0, 2), INF, "the rest is still there")


func test_a_shape_turned_off_is_built_without() -> void:
	var probe := HullProbe.new()
	probe.fraction(carrier, THROUGH_A, THROUGH_B, 1.0, 1)
	var part := _part_of(carrier)
	part.shape_owner_set_disabled(part.get_shape_owners()[0], true)
	probe.fraction(carrier, THROUGH_A, THROUGH_B, 1.0, 2)
	assert_eq(probe.builds, 2)


func test_a_ship_gone_leaves_no_trouble_for_the_next() -> void:
	var probe := HullProbe.new()
	probe.fraction(carrier, THROUGH_A, THROUGH_B, 1.0, 1)  # In the space when it goes.
	carrier.free()
	assert_ne(probe.fraction(b5, THROUGH_A, THROUGH_B, 1.0, 2), INF)
	assert_ne(probe.fraction(b5, THROUGH_A, THROUGH_B, 1.0, 3), INF)


func test_bodies_of_ships_gone_are_freed_once_there_are_many() -> void:
	var probe := HullProbe.new()
	var fighters: Array[Ship] = []
	for i in HullProbe.FORGET_FROM:
		var ship: Ship = Content.instantiate(&"b5:aurora_starfury")
		system.add_ship(ship)
		ship.place(Transform3D(Basis(), Vector3(100 * i, 0, -30000)))
		fighters.append(ship)
		probe.fraction(ship, THROUGH_A, THROUGH_B, 0.0, 1)
	assert_eq(probe.held(), HullProbe.FORGET_FROM)
	var last := fighters.pop_back() as Ship  # In the space when it goes.
	last.free()
	for ship in fighters.slice(0, 10):
		ship.free()
	assert_ne(probe.fraction(b5, THROUGH_A, THROUGH_B, 1.0, 2), INF, "a new body after the clean-up")
	assert_eq(probe.held(), HullProbe.FORGET_FROM - 11 + 1)
	assert_ne(probe.fraction(fighters[20], THROUGH_A, THROUGH_B, 0.0, 2), INF, "the others still answer")
