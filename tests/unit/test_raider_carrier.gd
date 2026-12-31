extends GutTest
## The owner's Raider carrier (ships/raiders/carrier/): how its engine and jets
## push it, its consoles, and its bay, which is open, lit and launches and
## takes back fighters. Loaded by path; the Sandbox loads it as b5:raider_carrier.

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


## Where a shot from [param a] to [param b] (the carrier's frame) meets its hull,
## asked as shots are (HullProbe); INF for a miss.
func _met(probe: HullProbe, a: Vector3, b: Vector3) -> float:
	return probe.fraction(carrier, a, b, 0.0, 1)


## [param r] metres from its axis, [param degrees] round it from starboard to the top.
func _round(r: float, degrees: float, z: float) -> Vector3:
	return Vector3(r * cos(deg_to_rad(degrees)), r * sin(deg_to_rad(degrees)), z)


func test_its_rings_struts_and_racks_are_solid() -> void:
	var probe := HullProbe.new()
	for i in 24:
		var at := i * 15.0 + 7.5  # Between racks and struts.
		assert_ne(_met(probe, _round(127, at, 40), _round(127, at, -130)), INF, "outer ring at %s" % at)
		assert_ne(_met(probe, _round(94, at, 40), _round(94, at, -130)), INF, "inner ring at %s" % at)
	for i in 6:
		assert_ne(_met(probe, _round(110, i * 60.0, 40), _round(110, i * 60.0, -130)), INF, "strut %d" % i)
	# Racks: twelve on the outer ring, six on the inner one, three behind the nose.
	for i in 12:
		assert_ne(_met(probe, _round(190, i * 30.0, 5), _round(150, i * 30.0, 5)), INF, "outer rack %d" % i)
	for i in 6:
		assert_ne(_met(probe, _round(150, 30 + i * 60.0, -38), _round(120, 30 + i * 60.0, -38)), INF, "middle rack %d" % i)
	for at in [90.0, 210.0, 330.0]:
		assert_ne(_met(probe, _round(110, at, -70), _round(80, at, -70)), INF, "front rack at %s" % at)


func test_there_is_open_space_between_its_rings() -> void:
	var probe := HullProbe.new()
	for i in 6:
		for r in [80.0, 110.0, 150.0]:
			var at := 15 + i * 60.0
			assert_eq(_met(probe, _round(r, at, 40), _round(r, at, -130)), INF, "%d m out at %s" % [r, at])


func test_it_launches_a_raider_fighter_from_its_bay() -> void:
	var room := _console("ReadyRoom")
	assert_not_null(room)
	assert_eq(carrier.small_craft_bays.size(), 1)
	if room == null or carrier.small_craft_bays.is_empty():
		return
	assert_eq(carrier.launch_ship_id, FIGHTER)
	await wait_physics_frames(2)
	assert_eq(ShipStorage.all_of(carrier).size(), 1, "its hangar")
	var kept := ObjectRecord.new()
	kept.kind = &"ship"
	kept.content_id = FIGHTER
	ShipStorage.all_of(carrier)[0].put(kept)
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
	var kept := ShipStorage.all_of(carrier)[0].stored()
	assert_eq(kept.map(func(r: ObjectRecord) -> StringName: return r.content_id), [FIGHTER], "kept in its hangar")


## Guns (owner, 2026-12-22): four light turrets, on the top and bottom of both
## cargo pods, half a Hyperion turret in size with two guns each.
func test_it_has_four_light_turrets_with_a_console_each() -> void:
	var turrets: Array[Turret] = []
	for i in 4:
		var console := _console("Turret%d" % (i + 1))
		assert_not_null(console, "Turret%d" % (i + 1))
		if console == null:
			return
		assert_eq(console.take(_aboard()), "", "a Raider with no rank may gun")
		var turret := (console.get_capability(TurretCapability) as TurretCapability).turret()
		assert_not_null(turret)
		assert_does_not_have(turrets, turret, "one console a turret")
		turrets.append(turret)
	var damage := 0.0
	for gun: Gun in carrier.guns.list():
		damage += gun.damage / gun.cooldown
		assert_eq(gun.speed, 1000.0)
	assert_eq(carrier.guns.list().size(), 8)
	assert_almost_eq(damage, 80.0, 0.001, "damage a second in all, a Raider fighter's")
	for turret in turrets:
		var at := carrier.to_local(turret.global_position)
		var up := carrier.global_basis.inverse() * turret.global_basis.y.normalized()
		assert_almost_eq(up, Vector3(0, signf(at.y), 0), Vector3.ONE * 0.001, "away from its pod")
		assert_almost_eq(turret.gun_axis(), -carrier.global_basis.z, Vector3.ONE * 0.001, "rests facing the nose")


func test_a_turret_covers_every_side() -> void:
	for way in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT,
			Vector3(0, 1, 1), Vector3(0, -1, 1), Vector3(1, 1, 0), Vector3(-1, -1, 0)]:
		var point := carrier.to_global(way.normalized() * 2000.0)
		var reached := carrier.find_children("*", "", true, false).any(
				func(n: Node) -> bool: return n is Turret and n.can_reach(point))
		assert_true(reached, "%s" % way)


func test_an_npc_gunner_shoots_an_enemy_fighter() -> void:
	var narn := galaxy.factions.create("Narn Regime")
	galaxy.factions.set_score(narn, raiders, -30)
	galaxy.factions.set_score(raiders, narn, -30)
	var enemy: Ship = Content.instantiate(&"b5:aurora_starfury")
	enemy.ship_id = galaxy.ids.next_ship()
	system.add_ship(enemy)
	enemy.faction_id = narn.faction_id
	enemy.place(Transform3D(Basis(), Vector3(300, 700, -1200)))
	if _console("Turret1") == null:
		fail_test("no turret")
		return
	assert_eq(_console("Turret1").take(_aboard()), "")
	system.ship_scanner_check()
	watch_signals(system.shots)
	await Ticks.run(480, 0, 4)
	assert_signal_emitted(system.shots, "hit", "aimed and hit")


## The Sandbox's carrier (owner, 2026-12-22): 24 Raider fighters and two EA cargo
## shuttles, hidden in hyperspace off the beam from Sol to Ran.
func test_the_sandbox_has_one_with_its_ships_aboard() -> void:
	galaxy.start_new_world()  # The Sandbox, the default.
	var hyperspace := galaxy.zones.hyperspace()
	assert_not_null(hyperspace)
	if hyperspace == null:
		return
	var found := hyperspace.get_ships().filter(func(s: Ship) -> bool: return s.faction and s.faction.resource_name == "Raiders")
	assert_eq(found.size(), 1)
	if found.size() != 1:
		return
	var ship := found[0] as Ship
	assert_eq(ResourceUID.ensure_path(ship.scene_file_path), SCENE, "the owner's model, not the stand-in")
	var ids := ShipStorage.all_of(ship)[0].stored().map(func(r: ObjectRecord) -> StringName: return r.content_id)
	assert_eq(ids.count(FIGHTER), 24)
	assert_eq(ids.count(&"b5:ea_shuttle_cargo"), 2)
	assert_eq(ids.size(), 26)
	for r in ShipStorage.all_of(ship)[0].stored():
		if r.content_id == &"b5:ea_shuttle_cargo":
			assert_not_null(r.transponder, "hacked (#61)")
			if r.transponder:
				assert_eq(r.transponder.faction_id, galaxy.factions.find_by_name("Earth Alliance").faction_id)
		else:
			assert_null(r.transponder)
	for i in 4:
		var console := ship.get_node_or_null("Consoles/Turret%d" % (i + 1)) as Console
		assert_true(console != null and console.occupant != null, "a gunner at turret %d" % (i + 1))
	# Where Io's ore comes in (owner, 2026-12-25; CommanderProwl).
	var sol := galaxy.zones.system_for_content(&"b5:sol_system").hyperspace_point
	var proxima := galaxy.zones.system_for_content(&"b5:proxima").hyperspace_point
	var beam := (sol - proxima).normalized()
	var from_proxima := ship.global_position - proxima
	assert_between((from_proxima - beam * from_proxima.dot(beam)).length(), 3000.0, 3674.0, "out of sight of the beam, but it feels it")
	# Out of the 15 km the gate opens at, or its own ships could never open it (owner, 2026-12-22; test_keep_station.gd).
	assert_almost_eq(from_proxima.dot(beam), CommanderRaid.STRIKE, 50.0)
	assert_not_null((ship.get_node("Consoles/Helm") as Console).occupant, "a helmsman holds it there")
	var picked := ShipLaunch.pick_craft(ship, ship.spawn_crew(Character.pilot_data("Raider 2", ship.faction_id, 0, galaxy.ids.next_pilot())))
	assert_not_null(picked.get("record"), "a Raider may take one: %s" % picked)
	if picked.get("record"):
		assert_eq((picked.record as ObjectRecord).content_id, FIGHTER, "a fighter first")


# Whoever left the helm with the stick over left it there: the empty ship spun
# ever faster, and nobody could dock with it (playtest, 2026-12-22).
func _turning_then_left() -> Console:
	await wait_physics_frames(2)
	var console := _console("Helm")
	var helm := console.get_capability(HelmCapability) as HelmCapability
	var pilot := _aboard()
	assert_true(console.occupy(pilot))
	helm.autospin = false
	carrier.angular_velocity = Vector3(0, deg_to_rad(2.0), 0)
	carrier.linear_velocity = Vector3(0, 0, -20)
	helm.input_rotation_throttle = Vector3(0, 1, 0)
	helm.throttle = Vector3(0, 0, -1)
	console.vacate(pilot)
	assert_eq(helm.input_rotation_throttle, Vector3.ZERO, "the stick is let go")
	assert_eq(helm.throttle, Vector3.ZERO, "and the throttle")
	return console


func test_it_stops_turning_when_its_helm_is_left() -> void:
	await _turning_then_left()
	await Ticks.run(480, 0, 2)
	assert_lt(rad_to_deg(carrier.angular_velocity.length()), 0.1, "still, 8 s later")
	assert_almost_eq(carrier.linear_velocity.length(), 20.0, 0.5, "but it coasts on")


func test_it_stops_turning_under_an_npc_with_nothing_to_do() -> void:
	var console: Console = await _turning_then_left()
	assert_true(console.occupy(_aboard()))
	await Ticks.run(480, 0, 2)
	assert_lt(rad_to_deg(carrier.angular_velocity.length()), 0.1)
