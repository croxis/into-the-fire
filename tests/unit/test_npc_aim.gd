extends GutTest
## Every NPC fighter brings its guns onto a target and keeps them there, however
## slowly it turns. The turn gains were fixed, tuned for the Starfury: a Raider
## fighter, a quarter as quick, swung back and forth across its target and
## never fired (2 shots to the defenders' 486 in a PvE wave; found 2026-12-13).

const Ticks := preload("res://tests/unit/ticks.gd")

var galaxy: Galaxy
var system: System


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "arena"
	system.arena = true
	galaxy.zones.add_system(system)


func _fighter(id: StringName, at: Vector3, velocity := Vector3.ZERO) -> Ship:
	var ship: Ship = Content.instantiate(id)
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	ship.place(Transform3D(Basis(), at))
	ship.linear_velocity = velocity
	return ship


## Of 30 s engaging [param target], the share of looks on aim in the last 15 s.
func _on_aim(id: StringName, at: Vector3, velocity := Vector3.ZERO) -> float:
	var ship := _fighter(id, Vector3.ZERO)
	var target := _fighter(&"b5:aurora_starfury", at, velocity)
	target.max_health = 1000000
	target.health = 1000000
	await Ticks.run(2, 0)
	var pilot := ship.spawn_crew(Character.pilot_data("Pilot", 0, 1, galaxy.ids.next_pilot()))
	(ship.get_node("Consoles/Cockpit") as Console).occupy(pilot)
	var on := 0
	var worst := ""
	gut.p("%s gains %s" % [id, Steering.turn_gains(ship)])
	for i in 450:
		if not pilot.ai_pilot.is_engaging():
			pilot.ai_pilot.engage(target)  # No hostile to its own thinking: it would break off.
		await Ticks.run(4, 2 + i * 4, 4)
		if i >= 225 and pilot.ai_pilot.wants_fire():
			on += 1
		if i % 38 == 0:
			worst += "%.0f " % rad_to_deg((-ship.global_basis.z).angle_to(target.global_position - ship.global_position))
	gut.p("%s at %s moving %s: on aim %.0f%%; degrees off each 2.5 s: %s" % [id, at, velocity, on / 2.25, worst])
	return on / 225.0


func test_a_starfury_holds_its_aim() -> void:
	assert_gt(await _on_aim(&"b5:aurora_starfury", Vector3(900, 0, -900)), 0.7)


func test_a_raider_holds_its_aim() -> void:
	assert_gt(await _on_aim(&"b5:raider_fighter", Vector3(900, 0, -900)), 0.7)


func test_a_raider_holds_its_aim_on_a_crossing_target() -> void:
	assert_gt(await _on_aim(&"b5:raider_fighter", Vector3(600, 300, -1200), Vector3(60, 0, 0)), 0.4)


func test_a_starfury_holds_its_aim_on_a_crossing_target() -> void:
	assert_gt(await _on_aim(&"b5:aurora_starfury", Vector3(600, 300, -1200), Vector3(60, 0, 0)), 0.4)


func test_a_ship_asked_while_held_still_is_measured_once_it_flies() -> void:
	# A wave rides out of the vortex frozen, when its inertia reads as 1: the
	# Starfury's gains, kept from then, left Raiders swinging as before.
	var ship := _fighter(&"b5:raider_fighter", Vector3.ZERO)
	await Ticks.run(1, 0)
	var flying := Steering.turn_gains(ship)
	ship.remove_meta(&"ai_turn_gains")
	ship.freeze = true
	Steering.turn_gains(ship)
	assert_false(ship.has_meta(&"ai_turn_gains"), "not kept from then")
	ship.freeze = false
	assert_eq(Steering.turn_gains(ship), flying)
	assert_gt(flying.damping.y, Steering.SPIN_DAMPING * 2.0)


func test_a_ship_whose_jets_gave_nothing_is_measured_again() -> void:
	var ship := _fighter(&"b5:raider_fighter", Vector3.ZERO)
	await Ticks.run(1, 0)
	var flying := Steering.turn_gains(ship)
	ship.remove_meta(&"ai_turn_gains")
	var engines := ship.get_node("Engines")
	for t in engines.thrusters:
		t.health = 0.0
	Steering.turn_gains(ship)
	for t in engines.thrusters:
		t.health = 1.0
	assert_eq(Steering.turn_gains(ship), flying)


func test_the_weaker_way_of_turning_sets_the_damping() -> void:
	var ship := _fighter(&"b5:raider_fighter", Vector3.ZERO)
	await Ticks.run(1, 0)
	var before: Vector3 = Steering.turn_gains(ship).damping
	ship.remove_meta(&"ai_turn_gains")
	for t in ship.get_node("Engines").thrusters:
		if t.max_torque_vector.normalized().y < -0.4:
			t.max_torque_vector *= 0.25  # Turns right a quarter as hard as left.
			t.max_force *= 0.25
	assert_gt((Steering.turn_gains(ship).damping as Vector3).y, before.y * 1.5)
