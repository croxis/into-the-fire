extends GutTest
## The owner's Raider carrier (ships/raiders/carrier/): how its engine and jets
## push it, its consoles, and its bay, which is open, lit and launches and
## takes back fighters. Loaded by path: b5:raider_carrier is still the stand-in.

const Ticks := preload("res://tests/unit/ticks.gd")
const SCENE := "res://ships/raiders/carrier/carrier.tscn"
const FIGHTER := &"b5:raider_fighter"
const G := 9.80665
const HANGAR_SURFACE := 2  # The bay's walls in the model (ea_plates_red_light).

var galaxy: Galaxy
var raiders: Faction
var system: System
var carrier: Ship
var engines: Node


func before_each() -> void:
	galaxy = preload("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)
	raiders = galaxy.factions.create("Raiders")
	system = preload("res://systems/system_template.tscn").instantiate()
	system.name = "epsilon"
	galaxy.zones.add_system(system)
	carrier = (load(SCENE) as PackedScene).instantiate()
	carrier.ship_id = galaxy.ids.next_ship()
	system.add_ship(carrier)
	carrier.faction_id = raiders.faction_id
	engines = carrier.get_node("Engines")


func _console(path: String) -> Console:
	return carrier.get_node_or_null("Consoles/" + path) as Console


func _aboard(rank := 0) -> Character:
	var pilot := carrier.spawn_crew(Character.pilot_data("Pilot", raiders.faction_id, 0, galaxy.ids.next_pilot()))
	assert_not_null(pilot, "room aboard")
	if pilot:
		pilot.rank = rank
	return pilot


func _crew_names(ship: Ship) -> Array:
	return ship.get_crew().filter(func(c: Character) -> bool: return not c.is_queued_for_deletion()) \
			.map(func(c: Character) -> String: return String(c.name))


func test_its_main_engine_gives_three_quarters_of_a_g() -> void:
	assert_eq(engines.main_axis(), Vector3.FORWARD)
	assert_almost_eq(engines.max_force_along(Vector3.FORWARD) / carrier.mass, 0.75 * G, 0.001)


func test_its_main_engine_pushes_through_its_centre_of_mass() -> void:
	engines.request_thrust(Vector3.FORWARD, Vector3.ZERO)
	assert_gt(engines.linear_force.length(), 0.0)
	var spin: Vector3 = engines.torque_force / carrier.inertia
	assert_lt(spin.length(), 1e-6, "rad/s2: no pitch or yaw under full power")
	assert_false(engines.main_thrusters[0].trimmed, "by its place, with no gyroscope")


func test_its_jets_push_it_every_way_without_turning_it() -> void:
	for way in [Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN]:
		engines.request_thrust(way, Vector3.ZERO)
		assert_almost_eq(engines.linear_force / carrier.mass, way * 0.1 * G, Vector3.ONE * 0.001, "%s" % way)
		assert_lt((engines.torque_force / carrier.inertia).length(), 1e-6, "%s: no turn" % way)
	engines.request_thrust(Vector3.BACK, Vector3.ZERO)
	assert_almost_eq(engines.linear_force.normalized(), Vector3.BACK, Vector3.ONE * 0.001)
	assert_lt((engines.torque_force / carrier.inertia).length(), 1e-6, "braking: no turn")


func test_it_turns_about_every_axis_without_being_pushed_along() -> void:
	for axis in [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]:
		engines.request_thrust(Vector3.ZERO, axis)
		var spin: Vector3 = engines.torque_force / carrier.inertia
		assert_gt(rad_to_deg(spin.dot(axis)), 0.2, "deg/s2 about %s" % axis)
		assert_lt((spin - axis * spin.dot(axis)).length(), 1e-6, "%s alone" % axis)
		assert_almost_eq(engines.linear_force / carrier.mass, Vector3.ZERO, Vector3.ONE * 0.001, "%s: no push" % axis)


func test_it_flips_to_brake_from_speed() -> void:
	var share: float = engines.max_force_along(Vector3.BACK) / engines.max_force_along(Vector3.FORWARD)
	assert_gt(share, 0.0)
	assert_lt(share, HelmCapability.FLIP_SHARE)


func test_its_consoles_can_be_taken_by_raiders_who_have_no_ranks() -> void:
	for path in ["Bridge", "Helm", "DeckControl", "ReadyRoom"]:
		var console := _console(path)
		assert_not_null(console, path)
		if console:
			assert_eq(console.take(_aboard()), "", path)


func test_bridge_and_helm_look_out_then_chase() -> void:
	for path in ["Bridge", "Helm"]:
		var console := _console(path)
		assert_not_null(console, path)
		if console:
			assert_eq(console.camera, carrier.get_node("Camera3DBridge"), path)
			assert_eq(console.views_in_turn().size(), 2, path)
	var camera := carrier.get_node("Camera3DBridge") as Camera3D
	assert_lt(camera.position.z, -129.0, "in front of the bridge windows, not inside the dome")
	assert_gt(camera.far, 40000.0, "sees as far as other capital ships do")


func test_its_helm_flies_its_own_engines() -> void:
	var helm_console := _console("Helm")
	assert_not_null(helm_console)
	if helm_console == null:
		return
	var helm := helm_console.get_capability(HelmCapability) as HelmCapability
	assert_eq(helm.ship, carrier)
	assert_eq(helm.system, engines)
	var out := helm.assist({"throttle": Vector3.ZERO, "rotation": Vector3.ZERO, "autospin": false,
			"autobreak": true}, Vector3.FORWARD * 8.0, Vector3.ZERO, 1.0 / 60.0)
	assert_eq(out[1], Vector3.ZERO, "slow: it keeps its heading")
	assert_gt(out[0].z, 0.0, "and brakes on its jets")


func test_its_bay_walls_are_solid() -> void:
	# The texture's alpha is a mask in X3, 34 of 255 all over: blended, the bay was see-through.
	var mesh := carrier.get_node("ra_carrier").find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var walls := mesh.get_active_material(HANGAR_SURFACE) as BaseMaterial3D
	assert_eq(walls.transparency, BaseMaterial3D.TRANSPARENCY_DISABLED)
	assert_true(walls.emission_enabled, "red lit")


func test_nothing_solid_blocks_the_bay() -> void:
	await wait_physics_frames(2)
	var space := carrier.get_world_3d().direct_space_state
	var box := BoxShape3D.new()
	box.size = Vector3(50, 40, 60)  # From inside the back wall to clear of the mouth.
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = carrier.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, -8, -87))
	assert_eq(space.intersect_shape(query).size(), 0)
	var ray := PhysicsRayQueryParameters3D.create(carrier.to_global(Vector3(0, 45, -300)), carrier.to_global(Vector3(0, 45, 0)))
	assert_false(space.intersect_ray(ray).is_empty(), "but the hull round it is solid")


func test_it_launches_a_raider_fighter_from_its_bay() -> void:
	var room := _console("ReadyRoom")
	assert_not_null(room)
	assert_eq(carrier.small_craft_bays.size(), 1)
	if room == null or carrier.small_craft_bays.is_empty():
		return
	assert_eq(carrier.launch_ship_id, FIGHTER)
	await wait_physics_frames(2)
	var pilot := _aboard()
	assert_eq(ShipLaunch.launch(carrier, pilot, galaxy.ids), "")
	var ships := system.get_node("ships").get_children().filter(func(n: Node) -> bool: return n is Ship and n != carrier)
	assert_eq(ships.size(), 1)
	var fighter := ships[0] as Ship
	var at := carrier.to_local(fighter.global_position)
	assert_between(at.z, -95.0, -56.0, "inside the bay")
	assert_almost_eq(-fighter.global_basis.z, -carrier.global_basis.z, Vector3.ONE * 0.001, "nose out")


func test_a_fighter_flying_slowly_into_the_bay_docks() -> void:
	var fighter: Ship = Content.instantiate(FIGHTER)
	fighter.ship_id = galaxy.ids.next_ship()
	system.add_ship(fighter)
	fighter.faction_id = raiders.faction_id
	fighter.spawn_crew(Character.pilot_data("Raider 1", raiders.faction_id, 0, galaxy.ids.next_pilot()))
	var bay := carrier.deck.request_dock(fighter)
	assert_not_null(bay, "cleared")
	if bay == null:
		return
	fighter.place(Transform3D(Basis(Vector3.UP, PI), carrier.to_global(Vector3(0, -8, -125))))  # Nose in.
	fighter.linear_velocity = Vector3(0, 0, 20.0)
	await Ticks.run(150, 0, 2)
	assert_true(not is_instance_valid(fighter) or fighter.is_queued_for_deletion(), "taken aboard")
	assert_has(_crew_names(carrier), "Raider 1")
