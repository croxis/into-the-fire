extends GutTest
## The Centauri Sentri: a gravimetric fighter with four chemical nozzles aft that light at the
## top of the throttle, its drive trimming the pitch they would give (owner, 2026-12-31).

var system: System
var ship: Ship
var engines: Node


func before_each() -> void:
	system = preload("res://systems/system_template.tscn").instantiate()
	add_child_autofree(system)
	ship = Content.instantiate(&"b5:sentri")
	system.add_ship(ship)
	engines = ship.get_node("Engines")


func _burn(linear: Vector3, turn := Vector3.ZERO) -> Array[Vector3]:
	engines.request_thrust(linear, turn)
	return ship.thrust(Vector3.ZERO, Basis())


func test_it_has_a_drive_and_four_nozzles_that_do_not_steer() -> void:
	assert_not_null(engines.gravimetric)
	assert_eq(engines.main_thrusters.size(), 4, "they push forward")
	for t in engines.main_thrusters:
		assert_false(t.steers, t.name)


## Against the drive's own figures: the numbers are the owner's to tune.
func test_it_pushes_every_way_and_hardest_ahead() -> void:
	var drive: GravimetricDrive = engines.gravimetric
	var nozzles := 0.0
	for t in engines.thrusters:
		nozzles += t.max_force_vector.length()
	assert_gt(nozzles, 0.0)
	assert_almost_eq(Steering.accelerations(ship).forward * ship.mass, drive.forward_force + nozzles, 100.0)
	assert_almost_eq(_burn(Vector3(0, 0, -drive.chemical_from))[0].z, -drive.forward_force, 100.0, "the drive alone")
	assert_almost_eq(_burn(Vector3(0, 0, 1))[0].z, drive.reverse_force, 100.0, "brakes on the drive")
	assert_almost_eq(_burn(Vector3(1, 0, 0))[0].x, drive.lateral_force, 100.0)
	assert_almost_eq(_burn(Vector3(0, 1, 0))[0].y, drive.vertical_force, 100.0)
	assert_gt(drive.forward_force, maxf(drive.reverse_force, maxf(drive.lateral_force, drive.vertical_force)))


func test_a_full_burn_does_not_turn_it() -> void:
	assert_lt(_burn(Vector3(0, 0, -1))[1].length(), 1.0, "N m")


func test_it_turns_on_its_drive() -> void:
	for i in 3:
		assert_gt(engines.gravimetric.torque[i], 0.0, "axis %d" % i)
		assert_almost_eq(engines.max_torque_about(i, 1.0), engines.gravimetric.torque[i], 100.0, "axis %d" % i)


func test_its_hull_is_convex_pieces_that_follow_the_wings() -> void:
	var shapes := ship.find_children("*", "CollisionShape3D", false, false)
	assert_eq(shapes.size(), 7)
	for s: CollisionShape3D in shapes:
		assert_true(s.shape is ConvexPolygonShape3D, s.name)
	assert_eq(ship.center_of_mass, Vector3.ZERO)


func test_its_guns_fire_ahead_and_are_alike() -> void:
	var guns: Array[Gun] = ship.guns.list()
	assert_eq(guns.size(), 2)
	for gun in guns:
		assert_gt(gun.global_basis.z.dot(Vector3.FORWARD), 0.99, "%s fires ahead" % gun.name)
		assert_eq([gun.damage, gun.cooldown, gun.speed], [15.0, 0.3, 800.0], gun.name)
		assert_not_null(gun.bolt_resource, gun.name)


func test_its_cockpit_flies_and_fires_it() -> void:
	var console := ship.get_node("Consoles/Cockpit") as Console
	var helm: HelmCapability = console.get_capability(HelmCapability)
	assert_eq(helm.ship, ship)
	assert_eq(helm.get_node(helm.system_node_path), engines)
	var weapons: WeaponsCapability = console.get_capability(WeaponsCapability)
	assert_eq(weapons.get_node(weapons.system_node_path), ship.guns)
	assert_not_null(console.hud_scene)
	assert_eq(console.other_cameras.size(), 1)
	assert_not_null(ship.sensor)
	assert_not_null(ship.get_node_or_null("Transponder"))

## Shot out, the drive still gives a little (owner, 2026-12-31): enough to turn and limp.
func test_with_its_drive_destroyed_it_can_still_turn_and_push_a_little() -> void:
	var drive: GravimetricDrive = engines.gravimetric
	drive.health = 0.0
	for turn: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		var torque := _burn(Vector3.ZERO, turn)[1]
		assert_almost_eq(torque, drive.torque * turn * drive.residual, Vector3.ONE * 100.0, "%s" % turn)
	assert_almost_eq(_burn(Vector3(1, 0, 0))[0].x, drive.lateral_force * drive.residual, 100.0, "a little sideways")
	assert_gt(drive.residual, 0.0)
