extends GutTest
## The Hyperion's engines (owner, 2026-11-29): its main engines give it 2 g at
## most; it has no reverse thrusters, so autobreak flips it to burn its main
## engines against its motion; rotation uses each thruster's own torque.
## Axis-independent: its model is being turned to face -Z.

const G := 9.80665

var galaxy: Galaxy
var hyperion: Ship
var engines: Node
var helm: HelmCapability


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	var ea := galaxy.factions.create("Earth Alliance")
	var system: System = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	hyperion = Content.instantiate(&"b5:hyperion")
	hyperion.ship_id = galaxy.ids.next_ship()
	system.add_ship(hyperion)
	hyperion.faction_id = ea.faction_id
	engines = hyperion.get_node("Engines")
	helm = (hyperion.get_node("Consoles/Helm") as Console).get_capability(HelmCapability) as HelmCapability


func test_its_nose_and_main_engines_face_forward() -> void:
	# The model was turned to the -Z-forward convention (owner, 2026-11-29).
	assert_eq(engines.main_axis(), Vector3.FORWARD, "its main engines push it forward (-Z)")
	var front: Vector3 = hyperion.get_node("Spawner/Bay3/ApproachFrontPort").global_position
	var rear: Vector3 = hyperion.get_node("Spawner/Bay1/ApproachRearPort").global_position
	var to_front := hyperion.global_basis.inverse() * (front - rear)
	assert_lt(to_front.z, 0.0, "its front bays are toward -Z")


func test_a_launched_fighter_faces_the_way_it_does() -> void:
	var spawner: Node3D = hyperion.get_node("Spawner")
	var spawn: Array = spawner.find_free_spawner()
	assert_false(spawn.is_empty())
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	add_child_autofree(fighter)
	spawn[0].spawn_ship(fighter)
	assert_almost_eq(-fighter.global_basis.z, -hyperion.global_basis.z, Vector3.ONE * 0.001)


func test_its_main_engines_give_two_g() -> void:
	var main: Vector3 = engines.main_axis()
	assert_almost_eq(engines.max_force_along(main) / hyperion.mass, 2.0 * G, 0.1)


func test_it_has_no_reverse_thrust() -> void:
	assert_eq(engines.max_force_along(-engines.main_axis()), 0.0)


func test_it_has_the_inertia_of_its_hull() -> void:
	# About a solid box of its size (255 x 270 x 1017 m), not Jolt's default.
	assert_gt(hyperion.inertia.x, 1e14)
	assert_gt(hyperion.inertia.y, 1e14)


func _autobreak(velocity: Vector3, spin := Vector3.ZERO) -> Array:
	return helm.assist({"throttle": Vector3.ZERO, "rotation": Vector3.ZERO, "autospin": false,
			"autobreak": true}, velocity, spin, 1.0 / 60.0)


func test_autobreak_turns_its_main_engines_into_its_motion_first() -> void:
	var main: Vector3 = engines.main_axis()
	# Moving the way its main engines push: burning them would speed it up.
	var out := _autobreak(main * 100.0)
	assert_ne(out[1], Vector3.ZERO, "it turns")
	assert_eq(out[0], Vector3.ZERO, "no burn while it points the wrong way")


func test_autobreak_burns_its_main_engines_once_turned() -> void:
	var main: Vector3 = engines.main_axis()
	# Turned: it moves against its main engines, so burning them slows it.
	var out := _autobreak(-main * 100.0)
	assert_eq(out[1], Vector3.ZERO, "no turning needed")
	assert_almost_eq(out[0].normalized(), main, Vector3.ONE * 0.001, "it burns them")
	assert_eq(_autobreak(-main * 0.5), [Vector3.ZERO, Vector3.ZERO], "nearly still: nothing")


func test_the_pilots_own_steering_wins() -> void:
	var main: Vector3 = engines.main_axis()
	var out := helm.assist({"throttle": Vector3.ZERO, "rotation": Vector3(0, 0.5, 0), "autospin": false,
			"autobreak": true}, main * 100.0, Vector3.ZERO, 1.0 / 60.0)
	assert_eq(out[1].y, 0.5, "yaw stays the pilot's")


func test_a_ship_with_reverse_thrust_brakes_as_before() -> void:
	var starfury: Ship = Content.instantiate(&"b5:aurora_starfury")
	add_child_autofree(starfury)
	var cockpit_helm := (starfury.get_node("Consoles/Cockpit") as Console).get_capability(HelmCapability) as HelmCapability
	assert_eq(cockpit_helm.flip_and_burn(Vector3(0, 0, -100), Vector3.ZERO), {}, "it has reverse thrusters")


func test_the_torque_applied_turns_it_the_way_commanded() -> void:
	# Ship.thrust applies the push. Its lever arms ignored the Engines node's own
	# turn (the Hyperion's is turned half a turn), so every turn came out
	# reversed: the right thrusters fired and it turned the other way.
	var com := Vector3.ZERO
	for dir in [1.0, -1.0]:
		engines.request_thrust(Vector3.ZERO, Vector3(0, dir, 0))
		var applied: Vector3 = hyperion.thrust(com, Basis())[1]
		assert_gt(applied.y * dir, 0.0, "yaw %s: applied torque turns it that way" % dir)
		assert_almost_eq(applied, engines.torque_force, Vector3.ONE * engines.torque_force.length() * 0.001,
				"what is applied is what the thrusters were chosen for")


func test_rotation_fires_the_thrusters_whose_torque_turns_it_that_way() -> void:
	# Yaw: the two outer main engines turn it opposite ways.
	for dir in [1.0, -1.0]:
		engines.request_thrust(Vector3.ZERO, Vector3(0, dir, 0))
		var torque: Vector3 = engines.torque_force
		assert_gt(torque.y * dir, 0.0, "yaw %s gives torque that way" % dir)
		for t in engines.thrusters:
			if t.power > 0.0:
				assert_gt(t.max_torque_vector.y * dir, 0.0, "%s turns it that way" % t.name)
