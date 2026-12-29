extends GutTest
## The EA medium freighter: bridge and helm consoles on its bridge camera, a
## virtual helm (no cockpit model), and how its one main engine pushes it.

const G := 9.80665

var galaxy: Galaxy
var ship: Ship
var engines: Node


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	ship = Content.instantiate(&"b5:ea_freighter_medium")
	ship.ship_id = galaxy.ids.next_ship()
	system.add_ship(ship)
	engines = ship.get_node("Engines")


func _fire(group: Array, power := 1.0) -> Array[Vector3]:
	for t in engines.thrusters:
		t.power = power if t in group else 0.0
	return ship.thrust(ship.center_of_mass, Basis.IDENTITY)


func test_helm_and_bridge_look_out_of_the_bridge_camera() -> void:
	var bridge := ship.get_node("Camera3DBridge")
	for path in ["Consoles/Bridge", "Consoles/Helm"]:
		var console := ship.get_node(path) as Console
		assert_eq(console.camera, bridge, path)
		assert_eq(console.views_in_turn().size(), 2, "%s: bridge, then chase" % path)
	assert_eq(ship.passenger_camera, bridge)


func test_its_helm_flies_its_own_engines() -> void:
	var helm := (ship.get_node("Consoles/Helm") as Console).get_capability(HelmCapability) as HelmCapability
	assert_eq(helm.ship, ship)
	assert_eq(helm.system, engines)


func test_its_main_engine_pushes_off_axis_but_a_gyroscope_trims_it() -> void:
	# The engine sits about 10.7 m above its centre of mass, because of the model.
	var engine: Node3D = engines.main_thrusters[0]
	assert_gt(absf(engine.position.y - ship.center_of_mass.y), 5.0, "off axis")
	var pushed := _fire(engines.main_thrusters)
	assert_gt(pushed[0].length(), 0.0)
	assert_almost_eq(pushed[1], Vector3.ZERO, Vector3.ONE * 1.0, "trimmed: no torque")
	engine.trimmed = false
	engine.calculate_vectors()
	var untrimmed := _fire(engines.main_thrusters)
	assert_gt(untrimmed[1].length(), 1e9, "without the gyroscope it would pitch")


func test_forward_thrust_is_one_g_and_reverse_just_under_a_g() -> void:
	assert_almost_eq(engines.max_force_along(Vector3.FORWARD) / ship.mass, 1.0 * G, 0.01)
	# Reverse thrusters were raised 25% (2026-12-29): 0.75 g became 0.94 g.
	assert_almost_eq(engines.max_force_along(Vector3.BACK) / ship.mass, 0.9375 * G, 0.01)


func test_reverse_thrust_does_not_turn_it() -> void:
	var pushed := _fire(engines.reverse_thrusters)
	assert_gt(pushed[0].length(), 0.0)
	assert_almost_eq(pushed[1], Vector3.ZERO, Vector3.ONE * 100.0)


func test_each_way_its_jets_push_it_without_turning_it() -> void:
	for axis in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN]:
		var group: Array = engines.thrusters.filter(func(t): return t.max_force_vector.normalized().dot(axis) > 0.9 and t.max_force < 1e8)
		assert_eq(group.size(), 2 if axis.y == 0.0 else 4, "jets for %s" % axis)
		var pushed := _fire(group)
		# Manoeuvring jets were raised 25% (2026-12-29): 0.1 g became 0.125 g.
		assert_almost_eq(pushed[0] / ship.mass, axis * 0.125 * G, Vector3.ONE * 0.05)
		assert_almost_eq(pushed[1], Vector3.ZERO, Vector3.ONE * 1000.0)
