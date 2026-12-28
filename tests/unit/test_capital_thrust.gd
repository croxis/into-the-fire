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


func test_a_launched_fighter_faces_out_of_its_side() -> void:
	# Its bays open to its sides: facing its bow, fighters wedged in them (2026-12-27).
	var spawner: Node3D = hyperion.get_node("Spawner")
	var spawn: Array = spawner.find_free_spawner()
	assert_false(spawn.is_empty())
	var fighter: Ship = Content.instantiate(&"b5:aurora_starfury")
	add_child_autofree(fighter)
	spawn[0].spawn_ship(fighter)
	assert_almost_eq(absf(fighter.global_basis.z.normalized().dot(hyperion.global_basis.x.normalized())), 1.0, 0.001)


func test_its_main_engines_give_two_g() -> void:
	var main: Vector3 = engines.main_axis()
	assert_almost_eq(engines.max_force_along(main) / hyperion.mass, 2.0 * G, 0.1)


func test_its_braking_jets_are_too_weak_to_replace_flip_and_burn() -> void:
	# Owner, 2026-12-20: manoeuvring jets to line up with a dock; big changes of
	# speed still need the main engines, so autobreak and NPCs flip.
	var share: float = engines.max_force_along(-engines.main_axis()) / engines.max_force_along(engines.main_axis())
	assert_gt(share, 0.0)
	assert_lt(share, HelmCapability.FLIP_SHARE)


func test_turning_does_not_push_it_along() -> void:
	# Its engines all pushed forward: 1 degree a second of turn cost 44 m/s.
	for axis in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, -1, 0)]:
		engines.request_thrust(Vector3.ZERO, axis)
		assert_gt(engines.torque_force.dot(axis), 0.0, "%s turns it" % axis)
		assert_almost_eq(engines.linear_force / hyperion.mass, Vector3.ZERO, Vector3.ONE * 0.001, "%s and no more" % axis)


func test_its_jets_push_it_every_way_without_turning_it() -> void:
	for way in [Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN, Vector3.BACK]:
		engines.request_thrust(way, Vector3.ZERO)
		var push: Vector3 = engines.linear_force / hyperion.mass
		assert_gt(push.dot(way), 0.5, "%s: enough to dock with" % way)
		assert_almost_eq(push.normalized(), way, Vector3.ONE * 0.001)
		assert_lt((engines.torque_force / hyperion.inertia).length(), 1e-6, "%s: no turn" % way)


func test_autobreak_at_docking_speed_uses_its_jets_and_does_not_turn() -> void:
	# Flipping end over end in front of a dock is no way to stop.
	var out := _autobreak(engines.main_axis() * 25.0)
	assert_eq(out[1], Vector3.ZERO, "it keeps its heading")
	assert_gt(out[0].z, 0.0, "and brakes")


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
	assert_eq(_autobreak(-main * 0.5)[1], Vector3.ZERO, "nearly still: no turning")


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


func test_autospin_stops_its_spin() -> void:
	# Its helm's PIDs had no gain, so it did nothing (found 2026-12-20).
	var out := helm.assist({"throttle": Vector3.ZERO, "rotation": Vector3.ZERO, "autospin": true,
			"autobreak": false}, Vector3.ZERO, Vector3(0, 0.02, 0), 1.0 / 60.0)
	assert_lt(out[1].y, 0.0)
