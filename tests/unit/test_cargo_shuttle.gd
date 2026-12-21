extends GutTest
## The EA cargo shuttle: 1000 m^3 hold, a virtual helm (no cockpit model), 1 g
## forward and 0.75 g reverse, and thrust that pushes it without turning it.

const G := 9.80665

var galaxy: Galaxy
var shuttle: Ship
var engines: Node


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	shuttle = Content.instantiate(&"b5:ea_shuttle_cargo")
	shuttle.ship_id = galaxy.ids.next_ship()
	system.add_ship(shuttle)
	engines = shuttle.get_node("Engines")


func _fire(group: Array, power := 1.0) -> Array[Vector3]:
	for t in engines.thrusters:
		t.power = power if t in group else 0.0
	return shuttle.thrust(shuttle.center_of_mass, Basis.IDENTITY)


func test_it_holds_a_thousand_cubic_metres() -> void:
	var hold := shuttle.get_node("CargoHold") as CargoHold
	assert_not_null(hold)
	assert_eq(hold.capacity_m3, 1000.0)


func test_its_helm_sits_at_a_virtual_cockpit_with_a_chase_view() -> void:
	var console := shuttle.get_node("Consoles/ConsoleHelm") as Console
	assert_eq(console.camera, shuttle.get_node("VirtualCockpit/Eye"))
	assert_eq(console.views_in_turn().size(), 2, "eye, then chase")
	assert_eq(shuttle.passenger_camera, shuttle.get_node("VirtualCockpit/Eye"))


func test_forward_thrust_is_one_g_and_reverse_three_quarters() -> void:
	assert_almost_eq(engines.max_force_along(Vector3.FORWARD) / shuttle.mass, 1.0 * G, 0.01)
	assert_almost_eq(engines.max_force_along(Vector3.BACK) / shuttle.mass, 0.75 * G, 0.01)


func test_forward_and_reverse_thrust_do_not_turn_it() -> void:
	for group in [engines.main_thrusters, engines.reverse_thrusters]:
		var pushed := _fire(group)
		assert_gt(pushed[0].length(), 0.0)
		assert_almost_eq(pushed[1], Vector3.ZERO, Vector3.ONE * 1.0, "no torque (N m) from %s" % [group])


func test_each_way_its_jets_push_it_without_turning_it() -> void:
	for axis in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN]:
		var group: Array = engines.thrusters.filter(func(t): return t.max_force_vector.normalized().dot(axis) > 0.9 and t.max_force < 5e6)
		assert_eq(group.size(), 2 if axis.y == 0.0 else 4, "jets for %s" % axis)
		var pushed := _fire(group)
		assert_almost_eq(pushed[0] / shuttle.mass, axis * 0.097 * G, Vector3.ONE * 0.05)
		assert_almost_eq(pushed[1], Vector3.ZERO, Vector3.ONE * 1.0)
