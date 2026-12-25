extends GutTest
## Systems' places in hyperspace come from the star catalogue (hyperspace slice
## 2, owner 2026-12-13): the star's place (System.star_name) in light years times
## Scenario.hyperspace_m_per_ly. 30 km a light year puts Ran and Sol 315 km apart,
## about 3.5 minutes for a Starfury at the 1.5 km/s limit. Scenario.hyperspace_points
## overrides a system's.

const LY_PER_PARSEC := 3.261563777

var galaxy: Galaxy


func before_each() -> void:
	galaxy = load("res://Galaxy.tscn").instantiate()
	add_child_autofree(galaxy)


func _testbox() -> Scenario:
	return (load(Content.path_of(&"b5:testbox")) as Scenario).duplicate()


func test_a_stars_place_is_its_light_years_times_the_scale() -> void:
	var at := StarPlaces.point_for("Ran", 30000.0)
	assert_almost_eq(at, Vector3(1.9012, 2.5439, -0.5296) * LY_PER_PARSEC * 30000.0, Vector3.ONE * 1.0)
	assert_almost_eq(StarPlaces.point_for("Ran", 60000.0), at * 2.0, Vector3.ONE * 0.01)


func test_an_unknown_star_or_no_scale_has_no_place() -> void:
	assert_eq(StarPlaces.point_for("", 30000.0), System.NO_HYPERSPACE_POINT)
	assert_eq(StarPlaces.point_for("Ran", 0.0), System.NO_HYPERSPACE_POINT)
	assert_eq(StarPlaces.point_for("Nowhere Star", 30000.0), System.NO_HYPERSPACE_POINT)


func test_the_scenario_scale_is_30_km_a_light_year() -> void:
	assert_eq(Scenario.new().hyperspace_m_per_ly, 30000.0)


func test_ran_and_sol_are_315_km_apart() -> void:
	galaxy.scenario_id = &"b5:sandbox"
	assert_true(galaxy.start_new_world())
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var sol := galaxy.zones.system_for_content(&"b5:sol_system")
	assert_almost_eq(ran.hyperspace_point.distance_to(sol.hyperspace_point), 315000.0, 500.0)
	assert_almost_eq(sol.hyperspace_point, Vector3.ZERO, Vector3.ONE, "Sol is the catalogue's origin")
	assert_false(galaxy.zones.hyperspace().has_hyperspace_point(), "hyperspace itself has none")


func test_a_scenario_may_still_put_a_system_by_hand() -> void:
	var by_hand := _testbox()
	by_hand.hyperspace_points = {&"b5:ran": Vector3(0, 0, 70000)} as Dictionary[StringName, Vector3]
	assert_eq(WorldBuilder.hyperspace_point_of(by_hand, &"b5:ran", "Ran"), Vector3(0, 0, 70000))
	assert_almost_eq(WorldBuilder.hyperspace_point_of(by_hand, &"b5:sol_system", "Sol"), Vector3.ZERO, Vector3.ONE)


func test_the_catalogue_can_be_waited_for() -> void:
	# It loads on a worker thread. A server places beacons once, as it builds the
	# world, so it needs the catalogue then, headless or not.
	var service := StarCatalogService.new()
	add_child_autofree(service)
	assert_null(service.catalog)
	var catalog: StarCatalog = service.require()
	assert_not_null(catalog, "loaded on return")
	assert_same(service.catalog, catalog)
	assert_false(service.is_loading())
	watch_signals(service)
	await wait_process_frames(2)  # The finished task's own message comes too late to matter.
	assert_signal_not_emitted(service, "catalog_ready", "announced once, by require")
	assert_same(service.require(), catalog, "at once the second time")


func test_the_exit_into_hyperspace_faces_the_nearest_beacon() -> void:
	# Out of a gate the next star is straight ahead, its beam under the ship.
	galaxy.scenario_id = &"b5:testbox"
	assert_true(galaxy.start_new_world())
	var ran := galaxy.zones.system_for_content(&"b5:ran")
	var sol := galaxy.zones.system_for_content(&"b5:sol_system")
	var proxima := galaxy.zones.system_for_content(&"b5:proxima")
	for pair: Array in [[ran, sol], [sol, proxima], [proxima, sol]]:
		var drive: JumpDrive
		for o: SpaceObject in pair[0].get_objects():
			if o.get_component(JumpGateControl):
				drive = o.get_component(JumpDrive)
		drive.open(0)
		drive.server_tick(drive.vortex_tick())
		var exit := drive.exit_point()
		var to_next: Vector3 = pair[1].hyperspace_point - exit.global_position
		assert_lt(rad_to_deg(exit.global_basis.z.angle_to(to_next)), 0.2, pair[0].title())  # 200 m beside the beam.
		assert_almost_eq(exit.global_basis.determinant(), 1.0, 1e-6)
